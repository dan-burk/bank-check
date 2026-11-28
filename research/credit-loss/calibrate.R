# Step 1 of the study: what the data say, before any model. Coverage of the
# class fields, then industry roll and loss rates by loan class (all years,
# calm years, stress years, and the spread of yearly values), and how much
# banks differ from each other. In-sample and descriptive: the out-of-sample
# test is oos.R. Run from the repo root (after 01_pull_classes.R):
#   Rscript research/credit-loss/calibrate.R
# Writes out/panel.rds (reused by oos.R / score.R), out/*.csv, and
# calibrate.txt here.

source("research/credit-loss/load.R")
source("research/credit-loss/rates.R")
options(width = 200)
DIR <- "research/credit-loss"
t0 <- Sys.time()
d <- cl_load_panel()
saveRDS(d, file.path(DIR, "out", "panel.rds"))
qs <- attr(d, "quarters")
yr <- d$RISDATE %/% 10000
pc <- function(x, k = 1) sprintf(paste0("%.", k, "f%%"), 100 * x)
txt <- c(sprintf("Panel: %d bank-quarter rows (%d filed), %d banks, %d..%d. Built in %.0f s.",
                 nrow(d), sum(d$filed), length(unique(d$CERT)), min(qs), max(qs),
                 as.numeric(difftime(Sys.time(), t0, units = "secs"))),
         sprintf("YTD-differenced CRE charge-offs checked against the quarterly fields: %d bank-quarters, %d (%s) off by more than $%dK -> NA.",
                 attr(d, "checks")[["ytd_checked"]], attr(d, "checks")[["ytd_mismatch"]],
                 pc(attr(d, "checks")[["ytd_mismatch"]] / attr(d, "checks")[["ytd_checked"]], 2), CL_TOL),
         sprintf("'Other' = total minus the seven classes; NA when the parts exceed the total (or a part is missing): loans %d, 30-89 %d, serious %d bank-quarters.",
                 attr(d, "checks")[["other_ln_misfit"]], attr(d, "checks")[["other_p3_misfit"]],
                 attr(d, "checks")[["other_s_misfit"]]))

# ---- 1. Coverage: share of filers reporting each input, by year --------------
f <- d[d$filed, ]
cov <- aggregate(cbind(s_tot = !is.na(f$s_tot), p3_tot = !is.na(f$p3_tot), nco_tot = !is.na(f$nco_tot),
                       alll = !is.na(f$LNATRES), s_res = !is.na(f$s_res), s_mult = !is.na(f$s_mult),
                       nco_res = !is.na(f$nco_res), nco_mult = !is.na(f$nco_mult),
                       nco_ci = !is.na(f$nco_ci), all_classes = complete.cases(
                         f[c(paste0("s_", CL_CLASS), paste0("p3_", CL_CLASS), paste0("nco_", CL_CLASS))])) ~
                   I(f$RISDATE %/% 10000), FUN = mean)
names(cov)[1] <- "year"
write.csv(cov, file.path(DIR, "out", "coverage_by_year.csv"), row.names = FALSE)
txt <- c(txt, "", "COVERAGE: share of filers with each input, by year (all_classes = every class's stocks and charge-offs):",
         capture.output(print(cbind(year = cov$year, round(cov[-1], 3)), row.names = FALSE)))

# ---- 2. Industry rates by class and period (in-sample, ratio of sums) -------
# Periods by the quarter the stocks are measured (t); the outcome runs to t+8.
PERIODS <- list(`1985-1988` = c(1985, 1988), `stress 1989-1991` = c(1989, 1991),
                `calm 2001-2006` = c(2001, 2006), `stress 2007-2010` = c(2007, 2010),
                `calm 2011-2019` = c(2011, 2019), `2020-2024` = c(2020, 2024))
ind_rates <- function(ct, ln, k) {
  r <- sum(ct$rn[k]) / sum(ct$rd[k])
  c(roll = r,
    loss8 = sum(ct$lf[k]) / (sum(ct$ls[k]) + r * sum(ct$lp[k])),
    per_serious8 = sum(ct$lf[k]) / sum(ct$ls[k]),
    serious_share = sum(ct$ls[k]) / sum(ln[k], na.rm = TRUE),
    p3_share = sum(ct$lp[k]) / sum(ln[k], na.rm = TRUE),
    nco8_share = sum(ct$lf[k]) / sum(ln[k], na.rm = TRUE))
}
rows <- list(); yearly <- list(); bank_spread <- list()
for (c in c("tot", CL_CLASS)) {
  ct <- cl_contrib(d, c, 8L)
  ln <- d[[paste0("ln_", c)]]
  # rows usable for both rates, so roll and loss use the same bank-quarters
  use <- ct$rd + ct$rn > 0 | ct$ls + ct$lp + abs(ct$lf) > 0
  use <- use & !is.na(ct$f) & !is.na(ln)
  for (pn in names(PERIODS)) {
    k <- use & yr >= PERIODS[[pn]][1] & yr <= PERIODS[[pn]][2]
    if (sum(k) < 100) next
    rows[[length(rows) + 1]] <- data.frame(class = c, period = pn, bank_qtrs = sum(k), t(ind_rates(ct, ln, k)))
  }
  # Yearly. Roll and loss need 30-89 (2001 on); the serious-only history
  # (serious stock, charge-offs, both per $ of loans) runs from 1984 / 1991.
  hs <- !is.na(ct$f) & !is.na(ct$s) & !is.na(ln)
  for (y in sort(unique(yr[hs]))) {
    k <- use & yr == y; kh <- hs & yr == y
    rates <- if (sum(k) >= 100) ind_rates(ct, ln, k)[c("roll", "loss8")] else c(roll = NA, loss8 = NA)
    yearly[[length(yearly) + 1]] <- data.frame(class = c, year = y, t(rates),
      per_serious8 = sum(ct$f[kh]) / sum(ct$s[kh]),
      serious_share = sum(ct$s[kh]) / sum(ln[kh]), nco8_share = sum(ct$f[kh]) / sum(ln[kh]))
  }
  # Bank to bank: each bank's own long-run rates, banks with >= 20 quarters
  # of problem loans and known outcomes
  ag <- aggregate(cbind(rn = ct$rn, rd = ct$rd, lf = ct$lf, ls = ct$ls, lp = ct$lp, lc = ct$lc) ~ d$CERT,
                  FUN = sum, subset = use)
  ag <- ag[ag$lc >= 20 & ag$rd > 0, ]
  ag$roll <- clamp01(ag$rn / ag$rd)
  ag$loss8 <- pmax(0, ag$lf / (ag$ls + ag$roll * ag$lp))   # uncapped, to show where L > 1
  q <- function(x) quantile(x, c(0.1, 0.25, 0.5, 0.75, 0.9), na.rm = TRUE)
  bank_spread[[c]] <- data.frame(class = c, banks = nrow(ag), what = c("roll", "loss8"),
                                 rbind(q(ag$roll), q(ag$loss8)), check.names = FALSE)
}
ind_tab <- do.call(rbind, rows); yearly <- do.call(rbind, yearly)
spread <- do.call(rbind, bank_spread)
write.csv(ind_tab, file.path(DIR, "out", "industry_rates_by_period.csv"), row.names = FALSE)
write.csv(yearly, file.path(DIR, "out", "industry_rates_by_year.csv"), row.names = FALSE)
write.csv(spread, file.path(DIR, "out", "bank_spread.csv"), row.names = FALSE)

# Ranges: 10th-90th percentile of the yearly industry values, years with
# with 30-89 days past due (2001 on: see coverage)
yk <- yearly[yearly$year >= 2001 & yearly$year <= 2024, ]
yr_rng <- do.call(rbind, lapply(split(yk, yk$class),
  function(y) data.frame(class = y$class[1],
    roll_p10 = quantile(y$roll, 0.1), roll_med = median(y$roll), roll_p90 = quantile(y$roll, 0.9),
    loss8_p10 = quantile(y$loss8, 0.1), loss8_med = median(y$loss8), loss8_p90 = quantile(y$loss8, 0.9),
    worst_year = y$year[which.max(y$nco8_share)], nco8_worst = max(y$nco8_share))))
write.csv(yr_rng, file.path(DIR, "out", "industry_rate_ranges.csv"), row.names = FALSE)

r3 <- function(x) { for (v in names(x)) if (is.double(x[[v]])) x[[v]] <- round(x[[v]], 3); x }
txt <- c(txt, "",
  "INDUSTRY RATES (ratio of sums over all banks; period = year the stocks are measured, outcome = next 8 quarters):",
  "  roll = new serious next quarter / 30-89 now; loss8 = 8-quarter charge-offs / (serious + roll x 30-89);",
  "  per_serious8 = 8-quarter charge-offs / serious alone; *_share = per $ of loans in the class.",
  capture.output(print(r3(ind_tab), row.names = FALSE)),
  "", "RANGES of the yearly industry rates, 2001-2024 (10th / median / 90th percentile of years; 30-89 starts in 2001):",
  capture.output(print(r3(yr_rng), row.names = FALSE)),
  "", "SERIOUS-ONLY HISTORY (no 30-89 needed), all loans: serious share of loans, next-8-quarter charge-offs per $ of loans and per $ serious:",
  capture.output(print(r3(yearly[yearly$class == "tot", c("year", "serious_share", "nco8_share", "per_serious8")]),
                       row.names = FALSE)),
  "", "BANK TO BANK: each bank's own long-run rates (banks with >= 20 quarters of problem loans), percentiles across banks:",
  capture.output(print(r3(spread), row.names = FALSE)))
writeLines(txt, file.path(DIR, "calibrate.txt"))
cat(txt, sep = "\n")
