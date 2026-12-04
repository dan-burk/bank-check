# Step 6 (Daniel, 2026-12-03): cap x horizon grid, judged first on failed
# banks. "Why are we capping on the worst history? Just roll out a run
# uncapped." Each of the two changes tested on its own:
#   cap in {flat (L <= 1), p90 (cap B, out of sample), none} x H in {4, 8}.
# Own rates by class (bank_cls), with 30-89, w = 0.5; same out-of-sample
# setup as oos.R / score.R. Per setting: cl_models() on the panel, the
# accuracy metrics here, then score.R (CL_EL / CL_TAG) for the failure
# backtest, failed banks' unshown loss and UFB. Reads out/panel.rds and
# what score.R reads; 2-4 minutes per setting:
#   Rscript research/credit-loss/grid.R flat_H4   ... once per tag (flat|p90|none x H4|H8)
#   Rscript research/credit-loss/grid.R           # all tags done -> grid.txt
# Writes grid.txt here and out/grid_*.csv.

source("research/credit-loss/load.R")
source("research/credit-loss/rates.R")
source("research/credit-loss/labels.R")
options(width = 220)
DIR <- "research/credit-loss"
# constants as in oos.R and caps_study.R; rows: every bank-quarter with a
# bank_cls estimate, as in regimes.R (oos.R also needs every model defined)
MIN_LN <- 5000; EVAL_FROM <- 2003
REG <- data.frame(name = c("calm 2003-06", "stress 2007-10", "2011-19", "COVID 2020-21", "2022 on"),
                  from = c(2003, 2007, 2011, 2020, 2022))
GRID <- expand.grid(CAP = c("flat", "p90", "none"), H = c(4L, 8L), stringsAsFactors = FALSE)
GRID$tag <- paste0(GRID$CAP, "_H", GRID$H)

d <- readRDS(file.path(DIR, "out", "panel.rds"))
ever_failed <- unique(cl_fail_events(from = as.Date("1997-01-01"))$CERT)

acc <- function(pr, ac, ln) {
  e <- (pr - ac) / ln * 1e4
  c(bank_qtrs = length(pr), bias = sum(pr) / sum(ac) - 1, mae_bp = mean(abs(e)), mean_err_bp = mean(e))
}

run_one <- function(i) {
  g <- GRID[i, ]
  m <- cl_models(d, modifyList(CL_PARAMS, list(H = g$H, CAP = g$CAP)))
  y <- m$RISDATE %/% 10000
  ev <- y >= EVAL_FROM & !is.na(m$actual) & !is.na(m$ln) & m$ln >= MIN_LN & !is.na(m$bank_cls)
  pred <- m$bank_cls; ac <- m$actual; ln <- m$ln
  n_banks <- length(unique(m$CERT[ev]))
  pooled <- acc(pred[ev], ac[ev], ln[ev])
  healthy <- ev & !m$CERT %in% ever_failed        # banks that never failed or got assistance 1997 on
  hb <- acc(pred[healthy], ac[healthy], ln[healthy])
  ri <- findInterval(y, REG$from); ri[ri == 0] <- NA   # before 2003: no regime (index 0 would drop rows)
  reg <- factor(REG$name[ri], levels = REG$name)
  stopifnot(length(reg) == length(y))
  rb <- sapply(REG$name, function(r) { k <- ev & reg %in% r; sum(pred[k]) / sum(ac[k]) - 1 })
  saveRDS(m, f <- file.path(DIR, "out", sprintf("el_grid_%s.rds", g$tag)))
  rm(m); gc()
  st <- system2("Rscript", file.path(DIR, "score.R"), env = c(paste0("CL_EL=", f), paste0("CL_TAG=", g$tag)),
                stdout = FALSE)
  stopifnot(st == 0)
  unlink(f)
  out <- data.frame(g, secs = as.numeric(difftime(Sys.time(), t0, units = "secs")), banks = n_banks, bank_qtrs = pooled[["bank_qtrs"]],
             mae_bp = pooled[["mae_bp"]], bias = pooled[["bias"]],
             healthy_qtrs = hb[["bank_qtrs"]], healthy_bias = hb[["bias"]], healthy_mae_bp = hb[["mae_bp"]],
             healthy_mean_err_bp = hb[["mean_err_bp"]],
             worst_regime = names(rb)[which.max(abs(rb))], worst_regime_bias = rb[which.max(abs(rb))],
             t(setNames(rb, paste0("bias_", REG$name))), check.names = FALSE, row.names = NULL)
  write.csv(out, file.path(DIR, "out", sprintf("grid_acc_%s.csv", g$tag)), row.names = FALSE)
}

t0 <- Sys.time()   # run_one's timing
arg <- commandArgs(trailingOnly = TRUE)
if (length(arg)) {
  stopifnot(length(arg) == 1, arg %in% GRID$tag)
  run_one(match(arg, GRID$tag))
  quit(save = "no")
}
a <- do.call(rbind, lapply(GRID$tag, function(t) read.csv(file.path(DIR, "out", sprintf("grid_acc_%s.csv", t)),
                                                         check.names = FALSE)))
s <- do.call(rbind, lapply(GRID$tag, function(t) read.csv(file.path(DIR, "out", sprintf("grid_score_%s.csv", t)))))
res <- merge(a, s, by = "tag", sort = FALSE)
write.csv(res, file.path(DIR, "out", "grid_results.csv"), row.names = FALSE)

r3 <- function(z) { for (v in names(z)) if (is.double(z[[v]])) z[[v]] <- round(z[[v]], 3); z }
pr <- function(z) capture.output(print(r3(z), row.names = FALSE))
txt <- c(sprintf("Cap x horizon grid (Daniel, Dec 3), own rates by class, w = 0.5. %.0f s over %d runs.",
                 sum(res$secs), nrow(res)),
  "CAP: flat = L <= 1; p90 = cap B, the class's industry p90 of yearly loss rates known at the date; none = no upper bound.",
  sprintf("Accuracy: bank-quarters %d on with >= $%dK of loans and a known outcome; bias = sum predicted / sum actual - 1;", EVAL_FROM, MIN_LN),
  "mae_bp = mean |predicted - actual| / loans. healthy = banks with no failure or assistance 1997 on.",
  "Failed banks (score.R): credit_share_found = credit hidden loss / (FDIC loss + reported equity) at the last report, median;",
  "auc_comb = failure within a year, combined rate + credit adjusted equity, all eras; overshoot = failed banks where",
  "rate + credit hidden loss exceeds the unshown loss. UFB at its last report ($M).",
  "", "ACCURACY:",
  pr(res[c("tag", "banks", "bank_qtrs", "mae_bp", "bias", "worst_regime", "worst_regime_bias",
           grep("^bias_", names(res), value = TRUE))]),
  "", "HEALTHY BANKS:", pr(res[c("tag", "healthy_qtrs", "healthy_bias", "healthy_mae_bp", "healthy_mean_err_bp")]),
  "", "FAILED BANKS AND UFB:",
  pr(res[c("tag", "failed_banks_found", "credit_share_found_median", "total_share_found_median", "overshoot",
           "failed_banks_auc", "bank_qtrs_auc", "auc_comb", "ufb_quarter", "ufb_el_m", "ufb_credit_hidden_m", "ufb_unshown_m")]))
writeLines(txt, file.path(DIR, "grid.txt"))
cat(txt, sep = "\n")
