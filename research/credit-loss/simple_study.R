# Step 7 (Daniel, 2026-12-03): "Why not just do roll rates?" Simple models
# against the cap grid (grid.R), same out-of-sample setup, failed banks first.
#   S1: roll rates on total loans, the bank's own last K quarters, no cap
#   S2: the same by class (sum of the 8 classes)
#   K = 4, 8, 12, 16; H = 4, 8; fixes F0 (average of quarterly ratios),
#   F1 (ratio of sums), F2 (low-bad-loan bucket at 0.5% and 1% of loans)
#   S3: flag only, quarter-over-quarter growth of nonaccrual / serious loans
# Formulas: simple.R. The scorer here repeats score.R's definitions for many
# EL vectors at once; `check` proves it gives score.R's numbers.
# Reads out/panel.rds, pipeline/out/marts/hidden_loss_history.parquet,
# pipeline/out/raw/failures.parquet. One part per call (each under 10 minutes):
#   Rscript research/credit-loss/simple_study.R check     # scorer vs score.R (cap B, H = 4)
#   Rscript research/credit-loss/simple_study.R ref       # grid settings with AUC ranges
#   Rscript research/credit-loss/simple_study.R S1_H4     # also S1_H8, S2_H4, S2_H8
#   Rscript research/credit-loss/simple_study.R flags     # S3
#   Rscript research/credit-loss/simple_study.R example   # why a loss rate can blow up
#   Rscript research/credit-loss/simple_study.R           # all parts done -> simple.txt
# Writes simple.txt here and out/simple_*.csv.

source("research/credit-loss/load.R")
source("research/credit-loss/rates.R")
source("research/credit-loss/simple.R")
source("research/credit-loss/labels.R")
options(width = 220)
DIR <- "research/credit-loss"
MIN_LN <- 5000; EVAL_FROM <- 2003   # as in oos.R, caps_study.R, grid.R
REG <- data.frame(name = c("calm 2003-06", "stress 2007-10", "2011-19", "COVID 2020-21", "2022 on"),
                  from = c(2003, 2007, 2011, 2020, 2022))
KS <- c(4L, 8L, 12L, 16L)
# F1_cap1 (not asked; the cap explanation): F1 with L <= 1
FIXES <- data.frame(fix = c("F0", "F1", "F2", "F2", "F1"), thr = c(NA, NA, 0.005, 0.01, NA),
                    cap = c(Inf, Inf, Inf, Inf, 1), name = c("F0", "F1", "F2_0.5%", "F2_1%", "F1_cap1"))
out_csv <- function(x, part) write.csv(x, file.path(DIR, "out", sprintf("simple_%s.csv", part)), row.names = FALSE)

d <- readRDS(file.path(DIR, "out", "panel.rds"))

# ---- Scoring context: everything that does not depend on the EL -----------------
hl <- as.data.frame(read_parquet("pipeline/out/marts/hidden_loss_history.parquet",
  col_select = c("CERT", "RISDATE", "ASSET", "EQTOT", "hidden_loss", "adj_equity_to_assets")))
k <- match(paste(hl$CERT, hl$RISDATE), paste(d$CERT, d$RISDATE))
stopifnot(!anyNA(k))
hl$LNATRES <- d$LNATRES[k]
asset <- ifelse(hl$ASSET > 0, hl$ASSET, NA)
eq_ta <- hl$EQTOT / asset
fl <- cl_fail_events(from = as.Date("1997-01-01"))
lab <- cl_label(hl, fl)
keep0 <- !lab$gone & is.finite(hl$adj_equity_to_assets) & is.finite(eq_ta)
qend <- as.Date(as.character(hl$RISDATE), "%Y%m%d")
# Failed banks (score.R): FAILURE 2000 on with an FDIC loss; the last report
# before failure, if within 200 days. unshown = FDIC loss + reported equity.
fl2 <- fl[fl$RESTYPE == "FAILURE" & fl$fail_date >= as.Date("2000-01-01") & !is.na(fl$COST), ]
rows_of <- split(seq_len(nrow(hl)), hl$CERT)
li <- vapply(seq_len(nrow(fl2)), function(i) {
  ix <- rows_of[[as.character(fl2$CERT[i])]]; ix <- ix[qend[ix] < fl2$fail_date[i]]
  if (!length(ix)) return(NA_integer_)
  j <- ix[which.max(hl$RISDATE[ix])]
  if (as.numeric(fl2$fail_date[i] - qend[j]) > 200) NA_integer_ else j
}, integer(1))
unshown <- (fl2$COST + pmax(hl$EQTOT[li], 0))[!is.na(li)]
li <- li[!is.na(li)]
ufb_row <- which(hl$CERT == UFB & hl$RISDATE == max(hl$RISDATE[hl$CERT == UFB]))
ever_failed <- unique(fl$CERT)
yr <- d$RISDATE %/% 10000
ri <- findInterval(yr, REG$from); ri[ri == 0] <- NA   # before 2003: no regime
reg <- factor(REG$name[ri], levels = REG$name)

# All metrics for one EL vector (one value per row of d) at horizon H
score_el <- function(el, actual) {
  e <- el[k]
  credit_hidden <- pmax(0, e - hl$LNATRES)
  adj_comb <- (hl$EQTOT - hl$hidden_loss - credit_hidden) / asset
  bt <- keep0 & is.finite(adj_comb)
  y <- lab$y[bt]
  sh <- ifelse(unshown > 0, credit_hidden[li] / unshown, NA)
  ev <- yr >= EVAL_FROM & !is.na(actual) & !is.na(d$ln_tot) & d$ln_tot >= MIN_LN & !is.na(el)
  hb <- ev & !d$CERT %in% ever_failed
  bias <- function(m) sum(el[m]) / sum(actual[m]) - 1
  rb <- sapply(REG$name, function(r) bias(ev & reg %in% r))
  p <- pct_worst(adj_comb[bt], hl$RISDATE[bt])
  ab <- auc_boot(p, y, hl$CERT[bt])   # 90% range, resampling failed banks (labels.R)
  data.frame(found_median = median(sh, na.rm = TRUE), failed_banks_found = sum(!is.na(sh)),
             auc_comb = auc(p, y), auc_lo90 = ab[["lo90"]], auc_hi90 = ab[["hi90"]],
             failed_banks_auc = length(unique(hl$CERT[bt][y])), bank_qtrs_auc = sum(bt),
             ufb_el_m = e[ufb_row] / 1000,
             bank_qtrs = sum(ev), mae_bp = mean(abs(el[ev] - actual[ev]) / d$ln_tot[ev]) * 1e4, bias = bias(ev),
             healthy_bias = bias(hb), healthy_err_bp = mean((el[hb] - actual[hb]) / d$ln_tot[hb]) * 1e4,
             worst_regime = names(rb)[which.max(abs(rb))], worst_regime_bias = rb[which.max(abs(rb))],
             t(setNames(rb, paste0("bias_", REG$name))), check.names = FALSE, row.names = NULL)
}
actual_H <- function(H) cl_contrib(d, "tot", H)$f

arg <- commandArgs(trailingOnly = TRUE)
part <- if (length(arg)) arg[1] else "summary"
t0 <- Sys.time()

if (part == "check") {
  # cap B, H = 4 through cl_models; grid.txt (score.R) has AUC 0.926, found 0.0076, UFB 539.0, 30.08 bp, +1.3%
  r <- score_el(cl_models(d, CL_PARAMS)$bank_cls, actual_H(4L))
  g <- merge(read.csv(file.path(DIR, "out", "grid_acc_p90_H4.csv")), read.csv(file.path(DIR, "out", "grid_score_p90_H4.csv")))
  stopifnot(all.equal(r$auc_comb, g$auc_comb), all.equal(r$found_median, g$credit_share_found_median),
            all.equal(r$ufb_el_m, g$ufb_el_m, tolerance = 1e-3), r$bank_qtrs_auc == g$bank_qtrs_auc,
            r$failed_banks_auc == g$failed_banks_auc, all.equal(r$mae_bp, g$mae_bp), all.equal(r$bias, g$bias),
            all.equal(r$healthy_bias, g$healthy_bias), r$bank_qtrs == g$bank_qtrs)
  out_csv(cbind(model = "check: cap B, H 4 (cl_models)", r), "check")
  cat("scorer matches score.R and grid.R for cap B, H = 4\n")
} else if (part == "ref") {
  # grid settings rescored here, for the AUC ranges (same numbers as grid.txt otherwise)
  g <- data.frame(tag = c("p90_H4", "flat_H8", "none_H8"), CAP = c("p90", "flat", "none"), H = c(4L, 8L, 8L))
  res <- do.call(rbind, lapply(seq_len(nrow(g)), function(i) {
    el <- cl_models(d, modifyList(CL_PARAMS, list(H = g$H[i], CAP = g$CAP[i])))$bank_cls
    cbind(model = paste("grid", g$tag[i]), H = g$H[i], K = NA, fix = g$CAP[i], score_el(el, actual_H(g$H[i])))
  }))
  out_csv(res, "ref")
} else if (grepl("^S[12]_H[48]$", part)) {
  S <- substr(part, 1, 2); H <- as.integer(substr(part, 5, 5))
  classes <- if (S == "S1") "tot" else CL_CLASS
  actual <- actual_H(H)
  res <- do.call(rbind, lapply(KS, function(K) do.call(rbind, lapply(seq_len(nrow(FIXES)), function(i) {
    el <- Reduce(`+`, lapply(classes, function(cls) sr_el(d, cls, H, K, FIXES$fix[i], FIXES$thr[i], FIXES$cap[i])))
    cbind(model = S, H = H, K = K, fix = FIXES$name[i], score_el(el, actual))
  }))))
  res$secs <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  out_csv(res, part)
} else if (part == "flags") {
  # S3 on the backtest rows (1997 on, report not yet stale): recall = failed banks flagged in
  # a report in the year before failure; lead = months from the first flag in the 3 years
  # before failure to the failure; precision / false rate per bank-quarter.
  # each row's next failure or assistance after the quarter end (a bank can have more than one)
  fd <- rep(as.Date(NA), nrow(hl))
  for (i in seq_len(nrow(fl))) {
    ix <- rows_of[[as.character(fl$CERT[i])]]; if (is.null(ix)) next
    nx <- ix[fl$fail_date[i] > qend[ix] & (is.na(fd[ix]) | fl$fail_date[i] < fd[ix])]
    fd[nx] <- fl$fail_date[i]
  }
  pre3 <- !is.na(fd) & as.numeric(fd - qend) <= 3 * 365
  res <- do.call(rbind, lapply(c(na = "na_tot", serious = "s_tot"), function(v) {
    f <- nq_flags(d[[v]], d$ln_tot, d$CERT, d$qi)[k, ]
    do.call(rbind, lapply(c("own", "ind"), function(w) {
      fg <- f[[w]] & keep0; y <- lab$y & keep0
      fb <- unique(hl$CERT[y])
      first <- tapply(as.numeric(fd - qend)[pre3 & fg], hl$CERT[pre3 & fg], max)   # max days = earliest flag
      surv <- keep0 & !hl$CERT %in% ever_failed
      sc <- -f$g; ok <- keep0 & !is.na(sc)
      data.frame(stock = v, vs = w, failed_banks = length(fb),
                 recall = mean(fb %in% hl$CERT[fg & y]),
                 flagged_3y = sum(names(first) %in% fb), lead_months_median = median(first[names(first) %in% fb]) / 30.44,
                 precision = sum(fg & y) / sum(fg), false_rate = sum(fg & !y) / sum(keep0 & !y),
                 survivor_flag_rate = sum(fg & surv) / sum(surv),
                 auc_growth = auc(pct_worst(sc[ok], hl$RISDATE[ok]), lab$y[ok]), bank_qtrs = sum(keep0))
    }))
  }))
  out_csv(res, "flags")
} else if (part == "example") {
  # Why a loss rate needs a bound: S1, F0 and F1, K = 4, H = 4. The eval bank-quarter
  # with the largest F0 expected loss per $ of loans, its window sums, and UFB.
  ct <- cl_contrib(d, "tot", 4L)
  W <- function(x, lag) win_sum(x, d$CERT, lag, 4L)
  el0 <- sr_el(d, "tot", 4L, 4L, "F0"); el1 <- sr_el(d, "tot", 4L, 4L, "F1")
  actual <- ct$f
  ev <- yr >= EVAL_FROM & !is.na(actual) & !is.na(d$ln_tot) & d$ln_tot >= MIN_LN & !is.na(el0)
  j <- which(ev)[which.max(el0[ev] / d$ln_tot[ev])]
  j <- c(j, which(d$CERT == UFB & d$RISDATE == max(d$RISDATE[d$CERT == UFB])))
  ex <- data.frame(CERT = d$CERT[j], RISDATE = d$RISDATE[j], loans = d$ln_tot[j], serious = ct$s[j], pd30_89 = ct$p3[j],
                   window_chargeoffs = W(ct$lf, 4)[j], window_serious = W(ct$ls, 4)[j], window_30_89 = W(ct$lp, 4)[j],
                   el_F0 = el0[j], el_F1 = el1[j], actual_next4 = actual[j], allowance = d$LNATRES[j])
  # quarters of the window: each quarter's own serious and next-4 charge-offs
  qs <- do.call(rbind, lapply(j, function(r) {
    w <- (r - 7):(r - 4); w <- w[d$CERT[w] == d$CERT[r]]
    data.frame(CERT = d$CERT[r], at = d$RISDATE[r], quarter = d$RISDATE[w], serious = ct$s[w], pd30_89 = ct$p3[w],
               chargeoffs_next4 = ct$f[w])
  }))
  out_csv(ex, "example"); out_csv(qs, "example_window")
} else {
  rd <- function(p) read.csv(file.path(DIR, "out", sprintf("simple_%s.csv", p)), check.names = FALSE)
  cols <- c("model", "H", "K", "fix", "found_median", "auc_comb", "auc_lo90", "auc_hi90", "ufb_el_m", "mae_bp", "bias",
            "healthy_bias", "worst_regime", "worst_regime_bias", "failed_banks_found", "failed_banks_auc",
            "bank_qtrs_auc", "bank_qtrs")
  runs <- do.call(rbind, lapply(c("ref", "S1_H4", "S1_H8", "S2_H4", "S2_H8"), function(p) rd(p)[cols]))
  r3 <- function(z) { for (v in names(z)) if (is.double(z[[v]])) z[[v]] <- round(z[[v]], 3); z }
  pr <- function(z) capture.output(print(r3(z), row.names = FALSE))
  txt <- c("Simple roll-rate models vs the cap grid (Daniel, Dec 3). Same out-of-sample setup and scoring as grid.R / score.R",
    "(simple_study.R check reproduces score.R for cap B, H = 4). S1 = total loans, S2 = by class; own last K quarters, no cap on L;",
    "F0 = average of quarterly ratios, F1 = ratio of sums, F2_x = banks with serious loans < x of loans (last K quarters) take",
    "the pooled rate of such bank-quarters. found_median = median share of failed banks' unshown loss (FDIC loss + equity) found",
    "by the credit hidden loss; auc_comb = combined rate + credit adjusted equity, failure within a year; mae_bp / bias on",
    "bank-quarters 2003 on with loans >= $5M; healthy = never failed or assisted 1997 on.",
    "", "ALL RUNS:", pr(runs),
    "", "S3 FLAGS (quarter-over-quarter growth / last quarter's loans; own = above the bank's mean + 2 sd of its last 8;",
    "ind = above the quarter's industry p95; recall = failed banks flagged in the year before failure; lead = months",
    "from the first flag in the 3 years before failure; false_rate = flagged non-failing bank-quarters / all of them):",
    pr(rd("flags")),
    "", "EXAMPLE (S1, K = 4, H = 4, $K): the eval bank-quarter with the largest F0 loss per $ of loans, and UFB:",
    pr(rd("example")), "", "Their lookback quarters:", pr(rd("example_window")))
  writeLines(txt, file.path(DIR, "simple.txt"))
  cat(txt, sep = "\n")
}
