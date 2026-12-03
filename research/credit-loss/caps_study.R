# Step 5 (Daniel, 2026-12-02): the loss-rate cap and thin histories.
#   Caps:  A flat L <= 1 (until now);  B per class, the class's industry p90
#          of yearly loss rates known at the forecast date;  C none.
#   Thin:  "own" = the bank's own class rate whenever it has any history
#          (until now);  "industry" = the industry class rate when the bank
#          has n < 20 quarters of that class's problem loans with a known outcome.
# Own rates by class, with 30-89, w = 0.5, K = 8. H = 4 (now the default),
# and H = 8 once. Formulas: caps.R and rates.R. Run after calibrate.R (needs
# out/panel.rds; about 3 minutes):
#   Rscript research/credit-loss/caps_study.R
# Writes caps.txt here and out/caps_*.csv.

source("research/credit-loss/load.R")
source("research/credit-loss/rates.R")
source("research/credit-loss/caps.R")
options(width = 220)
DIR <- "research/credit-loss"
t0 <- Sys.time()
d <- readRDS(file.path(DIR, "out", "panel.rds"))
yr <- d$RISDATE %/% 10000

# Daniel's regimes, by the year of the report. With 30-89 (2001 on) and the
# 2-year history requirement the test starts in 2003, as in regimes.R.
REG <- data.frame(name = c("calm 2003-06", "stress 2007-10", "2011-19", "COVID 2020-21", "2022 on"),
                  from = c(2003, 2007, 2011, 2020, 2022))
reg_of <- function(y) factor(REG$name[findInterval(y, REG$from)], levels = REG$name)
MIN_LN <- 5000     # $K: banks under $5M of loans left out, as in oos.R / regimes.R
VARIANTS <- expand.grid(cap = c("A_flat1", "B_p90", "C_none"), thin = c("own", "industry"),
                        stringsAsFactors = FALSE)
VARIANTS$id <- paste(VARIANTS$cap, VARIANTS$thin, sep = ".")
CAP_SHOW <- c(20031231L, 20061231L, 20101231L, 20191231L, 20211231L, 20251231L)

run_H <- function(H) {
  p <- modifyList(CL_PARAMS, list(H = H, L_MAX = Inf))   # caps are applied after, in cl_el_variant
  bank <- function(x, lag, K) win_sum(x, d$CERT, lag, K)
  ind  <- function(x, lag, K) ind_sum(x, d$qi, lag, K)
  tot <- cl_contrib(d, "tot", H)
  out <- data.frame(CERT = d$CERT, RISDATE = d$RISDATE, ln = d$ln_tot, actual = tot$f,
                    thin_bank = cl_rates(tot, bank, p)$n < p$N_FULL)
  for (v in VARIANTS$id) out[[v]] <- 0
  ev <- !is.na(out$actual) & !is.na(out$ln) & out$ln >= MIN_LN & yr >= 2003
  caps <- list(); binds <- list()
  for (c in CL_CLASS) {
    ct <- cl_contrib(d, c, H)
    bc <- cl_rates(ct, bank, p); ic <- cl_rates(ct, ind, p)
    yl <- cl_ind_yearly(ct, d$qi, yr, d[[paste0("ln_", c)]], H)
    cap_b <- cl_cap_oos(yl, d$qi)
    cap_of <- list(A_flat1 = 1, B_p90 = cap_b, C_none = Inf)
    for (i in seq_len(nrow(VARIANTS)))
      out[[VARIANTS$id[i]]] <- out[[VARIANTS$id[i]]] +
        cl_el_variant(bc, ic, cap_of[[VARIANTS$cap[i]]], VARIANTS$thin[i], p$N_FULL)
    sq <- match(CAP_SHOW, d$RISDATE)
    caps[[c]] <- data.frame(H = H, class = c, as_of = CAP_SHOW, cap_p90 = cap_b[sq],
                            years_known = sapply(d$qi[sq], function(q) sum(!is.na(yl$L) & yl$known_qi <= q)),
                            yearly_median_2001_24 = median(yl$L[yl$year <= 2024], na.rm = TRUE),
                            yearly_p90_2001_24 = unname(quantile(yl$L[yl$year <= 2024], 0.9, na.rm = TRUE)))
    has <- ev & !is.na(bc$L) & !is.na(bc$base) & bc$base > 0
    binds[[c]] <- data.frame(H = H, class = c, rows_with_own_rate = sum(has),
                             thin_share = mean(bc$n[has] < p$N_FULL),
                             above_1 = mean(bc$L[has] > 1), above_p90 = mean(bc$L[has] > cap_b[has]),
                             own_L_p99 = unname(quantile(bc$L[has], 0.99)))
    rm(ct, bc, ic); gc()
  }
  # Regression: cl_models must give cap A (CAP = "flat") and cap B (the
  # default since Dec 2) exactly, with the current thin rule
  if (H == 4L) {
    flat <- cl_models(d, modifyList(CL_PARAMS, list(H = H, CAP = "flat")))$bank_cls
    stopifnot(isTRUE(all.equal(flat, out$A_flat1.own)))
    rm(flat); gc()
    p90 <- cl_models(d, modifyList(CL_PARAMS, list(H = H, CAP = "p90")))$bank_cls
    stopifnot(isTRUE(all.equal(p90, out$B_p90.own)))
  }
  list(m = out[ev, ], caps = do.call(rbind, caps), binds = do.call(rbind, binds))
}

metrics <- function(m, H) {
  ok <- complete.cases(m[VARIANTS$id])
  m <- m[ok, ]
  y <- m$RISDATE %/% 10000
  idx <- seq_len(nrow(m))
  groups <- c(split(idx, reg_of(y)), list(pooled = idx))
  do.call(rbind, lapply(c("all banks", "thin history"), function(who) {
    do.call(rbind, lapply(names(groups), function(g) {
      k <- groups[[g]]; if (who == "thin history") k <- k[m$thin_bank[k]]
      ac <- m$actual[k]; ln <- m$ln[k]
      do.call(rbind, lapply(VARIANTS$id, function(v) {
        pr <- m[[v]][k]; e <- (pr - ac) / ln * 1e4
        data.frame(H = H, who = who, regime = g, variant = v,
                   as_of = sprintf("%d-%d", min(y[k]), max(y[k])), banks = length(unique(m$CERT[k])),
                   bank_qtrs = length(k), actual_bp = sum(ac) / sum(ln) * 1e4,
                   bias = sum(pr) / sum(ac) - 1, mae_bp = mean(abs(e)),
                   rank_corr = cor(pr / ln, ac / ln, method = "spearman"))
      }))
    }))
  }))
}

tm <- list()
res <- list()
for (H in c(4L, 8L)) {
  t1 <- Sys.time()
  r <- run_H(H)
  res[[as.character(H)]] <- list(met = metrics(r$m, H), caps = r$caps, binds = r$binds)
  tm[[as.character(H)]] <- as.numeric(difftime(Sys.time(), t1, units = "secs"))
  rm(r); gc()
}
met <- do.call(rbind, lapply(res, `[[`, "met"))
caps <- do.call(rbind, lapply(res, `[[`, "caps"))
binds <- do.call(rbind, lapply(res, `[[`, "binds"))
write.csv(met, file.path(DIR, "out", "caps_metrics.csv"), row.names = FALSE)
write.csv(caps, file.path(DIR, "out", "caps_p90.csv"), row.names = FALSE)
write.csv(binds, file.path(DIR, "out", "caps_binds.csv"), row.names = FALSE)

r3 <- function(z) { for (v in names(z)) if (is.double(z[[v]])) z[[v]] <- round(z[[v]], 3); z }
pr <- function(z) capture.output(print(r3(z), row.names = FALSE))
txt <- c(sprintf("Cap and thin-history study. H = 4: %.0f s, H = 8: %.0f s, total %.0f s.", tm[["4"]], tm[["8"]],
                 as.numeric(difftime(Sys.time(), t0, units = "secs"))),
  "Own rates by class, with 30-89, w = 0.5. Same bank-quarters for every variant (loans >= $5M, 2003 on).",
  "bias = sum predicted / sum actual - 1; mae_bp = mean |predicted - actual| / loans per bank-quarter;",
  "rank_corr = Spearman of predicted vs actual per $ of loans. thin history = the bank's all-loans n < 20.",
  "", "1. OUT OF SAMPLE BY REGIME (variant = cap.thin-rule):", pr(met),
  "", "2. CAP B: the class's p90 of yearly industry loss rates known at each date (fallback 1 if < 3 years known):",
  pr(caps),
  "", "3. HOW OFTEN THE CAP BINDS on the bank's own class rate (eval bank-quarters with an own rate):",
  pr(binds))
writeLines(txt, file.path(DIR, "caps.txt"))
cat(txt, sep = "\n")
