# Step 3: a throwaway prototype, only to test the estimates. Not wired into
# any mart or the app. Adds the credit hidden loss to the rate hidden loss
# (hidden_loss_history), then: UFB quarter by quarter, the 2026 Q3 ranking,
# a backtest against past failures, and the failed banks' FDIC loss
# estimates as a check on size. Run after oos.R:
#   Rscript research/credit-loss/score.R
# Reads out/el_default.rds (CL_PARAMS: H = 4, cap B), out/panel.rds,
# pipeline/out/marts/hidden_loss_history.parquet, pipeline/out/raw/failures.parquet.
# Writes score.txt here and out/score_*.csv. grid.R runs it on other
# settings: CL_EL = the EL file to read, CL_TAG = a name; then it writes only
# out/grid_score_<tag>.csv (one summary row) and nothing else.

source("research/credit-loss/rates.R")
source("research/credit-loss/labels.R")   # UFB, cl_fail_events(), cl_label(), pct_worst(), auc()
options(width = 220)
DIR <- "research/credit-loss"

# Which EL column of el_default.rds is "expected credit loss": the out-of-sample
# winner (oos.txt): the bank's own rates by class, industry class rates only
# where the bank has no usable history for a class (a thin history keeps the
# bank's own rate; z is reported only).
CREDIT_MODEL <- "bank_cls"
TOP <- 0.05; FLAG_AT <- 0.02           # watch list = worst 5%; flag = adjusted equity < 2% of assets
ERA_BREAKS <- c(1996, 2007, 2012, 2021, 2030)
ERA_NAMES  <- c("1997-2007", "2008-2012", "2013-2021", "2022-2026")

# ---- Inputs -------------------------------------------------------------------
# grid.R runs this on other settings: CL_EL = an EL file from cl_models(),
# CL_TAG = its name; then only a one-row summary is written (out/grid_score_<tag>.csv)
EL_FILE <- Sys.getenv("CL_EL", file.path(DIR, "out", "el_default.rds"))
TAG <- Sys.getenv("CL_TAG", "")
m <- readRDS(EL_FILE)
d <- readRDS(file.path(DIR, "out", "panel.rds"))
stopifnot(identical(m$CERT, d$CERT), identical(m$qi, d$qi))
m$LNATRES <- d$LNATRES; m$na_tot <- d$na_tot
hl <- as.data.frame(read_parquet("pipeline/out/marts/hidden_loss_history.parquet",
  col_select = c("CERT", "RISDATE", "ASSET", "EQTOT", "hidden_loss", "adj_equity_to_assets", "loss_htm", "loss_loans")))
k <- match(paste(hl$CERT, hl$RISDATE), paste(m$CERT, m$RISDATE))
stopifnot(!anyNA(k))
x <- cbind(hl, m[k, c("ln", "s", "p3", "na_tot", "LNATRES", "z", "n_hist", "r_bank", "L_bank", "r_ind", "L_ind",
                      names(CL_MODELS))])
x$el <- x[[CREDIT_MODEL]]
# The allowance is already out of equity (provisions are expenses), so only
# expected loss above it is hidden. Missing allowance -> NA, not 0.
x$credit_hidden <- pmax(0, x$el - x$LNATRES)
x$total_hidden <- x$hidden_loss + x$credit_hidden
asset <- ifelse(x$ASSET > 0, x$ASSET, NA)
x$adj_credit <- (x$EQTOT - x$credit_hidden) / asset
x$adj_comb <- (x$EQTOT - x$total_hidden) / asset
x$eq_ta <- x$EQTOT / asset
for (s in c("eq_ta", "adj_equity_to_assets", "adj_credit", "adj_comb"))
  x[[paste0("p_", s)]] <- pct_worst(x[[s]], x$RISDATE)   # share of banks at or below: small = worst

# ---- UFB quarter by quarter ------------------------------------------------------
u <- x[x$CERT == UFB & x$RISDATE >= 20240930, ]
mn <- function(v) round(v / 1000, 1)
ufb_tab <- data.frame(quarter = u$RISDATE, equity = mn(u$EQTOT), nonaccrual_90 = mn(u$s), pd30_89 = mn(u$p3),
  allowance = mn(u$LNATRES), roll = round(u$r_bank, 3), loss_rate = round(u$L_bank, 3), z = round(u$z, 2),
  exp_loss = mn(u$el), exp_loss_ind_cls = mn(u$ind_cls), credit_hidden = mn(u$credit_hidden), rate_hidden = mn(u$hidden_loss),
  adj_eq_rate = round(100 * u$adj_equity_to_assets, 2), adj_eq_comb = round(100 * u$adj_comb, 2),
  pct_rate = round(100 * u$p_adj_equity_to_assets, 1), pct_comb = round(100 * u$p_adj_comb, 1))

# ---- Newest quarter: how the ranking changes -----------------------------------
q_new <- max(x$RISDATE)
nw <- x[x$RISDATE == q_new & !is.na(x$p_adj_comb), ]
top_rate <- nw$p_adj_equity_to_assets <= TOP; top_comb <- nw$p_adj_comb <= TOP
moved <- data.frame(stays = sum(top_rate & top_comb), new_in = sum(!top_rate & top_comb),
                    drops_out = sum(top_rate & !top_comb), banks = nrow(nw),
                    with_credit_hidden = sum(nw$credit_hidden > 0),
                    credit_hidden_over_1pct_assets = sum(nw$credit_hidden > 0.01 * nw$ASSET),
                    industry_exp_loss_bn = sum(nw$el) / 1e6,
                    industry_credit_hidden_bn = sum(nw$credit_hidden) / 1e6,
                    industry_rate_hidden_bn = sum(nw$hidden_loss) / 1e6)
# Overlap with the rate piece: nonaccrual loans are not in the maturity
# buckets (RC-C memo 2), so only 30-89 and 90+ accruing loans are in both.
# Upper bound on what is counted twice: their balance x the bank's modeled
# rate loss per $ of bucketed loans.
p9 <- d$p9_tot[match(paste(nw$CERT, nw$RISDATE), paste(d$CERT, d$RISDATE))]
moved$overlap_bound_bn <- sum(pmin(nw$credit_hidden, nw$loss_loans / nw$ln * (nw$p3 + p9)), na.rm = TRUE) / 1e6
worst <- nw[order(nw$adj_comb), ][1:15, ]
names_new <- as.data.frame(read_parquet(sprintf("pipeline/out/raw/risdate.%d.parquet", q_new),
                                        col_select = c("CERT", "NAMEFULL", "STALP")))
worst$name <- substr(names_new$NAMEFULL[match(worst$CERT, names_new$CERT)], 1, 30)
worst_tab <- with(worst, data.frame(CERT, name, assets_bn = round(ASSET / 1e6, 2),
  adj_eq_rate = round(100 * adj_equity_to_assets, 2), adj_eq_comb = round(100 * adj_comb, 2),
  credit_hidden_m = mn(credit_hidden), rate_hidden_m = mn(hidden_loss),
  pct_rate = round(100 * p_adj_equity_to_assets, 1)))

# ---- Backtest: failures within a year of the report going public ----------------
fl <- cl_fail_events(from = as.Date("1997-01-01"))
x$qend <- as.Date(as.character(x$RISDATE), "%Y%m%d")
x <- cbind(x, cl_label(x, fl))
bt <- x[!x$gone & is.finite(x$adj_equity_to_assets) & is.finite(x$adj_comb) & is.finite(x$eq_ta), ]
bt$era <- cut(as.integer(format(bt$pub, "%Y")), ERA_BREAKS, labels = ERA_NAMES)
# re-rank on the scored sample only, so every score ranks the same banks
for (s in c("eq_ta", "adj_equity_to_assets", "adj_credit", "adj_comb"))
  bt[[paste0("p_", s)]] <- pct_worst(bt[[s]], bt$RISDATE)
SC <- c(eq_ta = "Reported equity / assets", adj_equity_to_assets = "Current: after rate hidden loss",
        adj_credit = "After credit hidden loss only", adj_comb = "Combined: rate + credit hidden loss")
bt_tab <- do.call(rbind, lapply(c("all", ERA_NAMES), function(e) {
  b <- if (e == "all") bt else bt[bt$era == e, ]
  do.call(rbind, lapply(names(SC), function(s) {
    p <- b[[paste0("p_", s)]]; v <- b[[s]]; y <- b$y
    fb <- unique(b$CERT[y])
    flag <- v < FLAG_AT
    data.frame(era = e, score = s, failed_banks = length(fb), auc = auc(p, y),
      caught_top5 = sum(tapply(p[y] <= TOP, b$CERT[y], any)),
      top5_false_bankqtrs = sum(p <= TOP & !y),
      flag_caught = sum(tapply(flag[y], b$CERT[y], any)),
      flag_false_bankqtrs = sum(flag & !y),
      flag_false_rate = sum(flag & !y) / sum(!y),
      flag_precision = sum(flag & y) / max(1, sum(flag)))
  }))
}))
# Each 2022+ failure: its percentile in the 4 reports before failure
fr <- bt[bt$y & bt$RISDATE >= 20210000, c("CERT", "RISDATE", "p_eq_ta", "p_adj_equity_to_assets", "p_adj_comb",
                                           "adj_equity_to_assets", "adj_comb", "credit_hidden", "ASSET")]
fr$name <- substr(fl$NAME[match(fr$CERT, fl$CERT)], 1, 26)
fr <- fr[order(fr$CERT, fr$RISDATE), ]

# ---- Failed banks: FDIC loss estimate as a check on size --------------------------
# At the last report before failure, the loss the report did not show is at
# least the FDIC's loss plus the equity the bank still reported:
#   unshown = COST + EQTOT (the asset losses that took equity from EQTOT to -COST).
# It also holds costs that are not credit or rate losses (resolution costs,
# lost franchise), so it is an upper bound on what a credit estimate should find.
fl2 <- fl[fl$RESTYPE == "FAILURE" & fl$fail_date >= as.Date("2000-01-01") & !is.na(fl$COST), ]
lr <- do.call(rbind, lapply(seq_len(nrow(fl2)), function(i) {
  b <- x[x$CERT == fl2$CERT[i] & x$qend < fl2$fail_date[i], ]
  if (!nrow(b)) return(NULL)
  b <- b[which.max(b$RISDATE), ]
  if (as.numeric(fl2$fail_date[i] - b$qend) > 200) return(NULL)   # last report too old
  e8 <- d[d$CERT == fl2$CERT[i] & d$RISDATE <= b$RISDATE, ]
  e8 <- tail(e8, 9)
  data.frame(CERT = b$CERT, name = substr(fl2$NAME[i], 1, 26), fail_date = fl2$fail_date[i],
             last_q = b$RISDATE, ASSET = b$ASSET, EQTOT = b$EQTOT, COST = fl2$COST[i],
             s = b$s, p3 = b$p3, alll = b$LNATRES, el = b$el, credit_hidden = b$credit_hidden,
             rate_hidden = b$hidden_loss,
             nco_last8 = sum(e8$nco_tot[-1], na.rm = TRUE), s_8q_before = e8$s_tot[1])
}))
lr$unshown <- lr$COST + pmax(lr$EQTOT, 0)
lr$era <- cut(as.integer(format(lr$fail_date, "%Y")), c(1999, 2007, 2012, 2030),
              labels = c("2000-2007", "2008-2012", "2013-2026"))
lr$cost_per_serious <- ifelse(lr$s > 0, lr$COST / lr$s, NA)
lr$unshown_per_serious <- ifelse(lr$s > 0, lr$unshown / lr$s, NA)
lr$credit_share_found <- ifelse(lr$unshown > 0, lr$credit_hidden / lr$unshown, NA)
lr$total_share_found <- ifelse(lr$unshown > 0, (lr$credit_hidden + lr$rate_hidden) / lr$unshown, NA)
lr$nco8_per_serious <- ifelse(lr$s_8q_before > 0, lr$nco_last8 / lr$s_8q_before, NA)
qq <- function(v) sprintf("%.2f [%.2f-%.2f]", median(v, na.rm = TRUE), quantile(v, 0.25, na.rm = TRUE),
                          quantile(v, 0.75, na.rm = TRUE))
fail_cal <- do.call(rbind, lapply(c("all", levels(lr$era)), function(e) {
  b <- if (e == "all") lr else lr[lr$era == e, ]
  data.frame(era = e, failures = nrow(b), cost_per_serious = qq(b$cost_per_serious),
             unshown_per_serious = qq(b$unshown_per_serious),
             nco8_per_serious = qq(b$nco8_per_serious),
             credit_share_found = qq(b$credit_share_found), total_share_found = qq(b$total_share_found),
             share_with_credit_hidden = round(mean(b$credit_hidden > 0, na.rm = TRUE), 2),
             overshoot = sum(b$credit_hidden + b$rate_hidden > b$unshown, na.rm = TRUE))
}))

# ---- Write --------------------------------------------------------------------------
if (nzchar(TAG)) {
  b <- bt_tab[bt_tab$era == "all" & bt_tab$score == "adj_comb", ]
  uq <- ufb_tab[ufb_tab$quarter == max(ufb_tab$quarter), ]
  write.csv(data.frame(tag = TAG, failed_banks_auc = b$failed_banks, bank_qtrs_auc = nrow(bt), auc_comb = b$auc,
                       failed_banks_found = sum(!is.na(lr$credit_share_found)),
                       credit_share_found_median = median(lr$credit_share_found, na.rm = TRUE),
                       total_share_found_median = median(lr$total_share_found, na.rm = TRUE),
                       overshoot = fail_cal$overshoot[fail_cal$era == "all"],
                       ufb_quarter = uq$quarter, ufb_el_m = uq$exp_loss, ufb_credit_hidden_m = uq$credit_hidden,
                       ufb_unshown_m = lr$unshown[lr$CERT == UFB] / 1000),
            file.path(DIR, "out", sprintf("grid_score_%s.csv", TAG)), row.names = FALSE)
  quit(save = "no")
}
write.csv(ufb_tab, file.path(DIR, "out", "score_ufb.csv"), row.names = FALSE)
write.csv(bt_tab, file.path(DIR, "out", "score_backtest.csv"), row.names = FALSE)
write.csv(lr, file.path(DIR, "out", "score_failed_banks.csv"), row.names = FALSE)
write.csv(fr, file.path(DIR, "out", "score_failed_2021on.csv"), row.names = FALSE)
r3 <- function(z) { for (v in names(z)) if (is.double(z[[v]])) z[[v]] <- round(z[[v]], 3); z }
txt <- c(sprintf("Credit EL model: %s (%s), H = %d, cap %s, out-of-sample rates. $ millions unless noted.", CREDIT_MODEL,
                 CL_MODELS[[CREDIT_MODEL]], CL_PARAMS$H, CL_PARAMS$CAP),
  "", sprintf("UFB (CERT 29566) quarter by quarter. nonaccrual_90 = nonaccrual + 90+ days; roll/loss_rate (%d-quarter)/z = its own rates and credibility;", CL_PARAMS$H),
  "adj_eq_* = equity after hidden losses / assets (%); pct_* = % of banks at or below (small = worse).",
  capture.output(print(ufb_tab, row.names = FALSE)),
  "", sprintf("NEWEST QUARTER %d: worst-5%% lists, rate-only vs combined:", q_new),
  capture.output(print(r3(moved), row.names = FALSE)),
  "", "Worst 15 by combined adjusted equity / assets:", capture.output(print(worst_tab, row.names = FALSE)),
  "", sprintf("BACKTEST (failure or assistance 1997-2026 + UFB; fail within a year after the report is public). Scores ranked on the same %d bank-quarters.", nrow(bt)),
  sprintf("caught_top5 = failed banks in the worst 5%% at least once; flag = adjusted equity < %.0f%% of assets.", 100 * FLAG_AT),
  "flag_false_rate = flagged non-failing bank-quarters / all non-failing; flag_precision = share of flags that failed within a year.",
  capture.output(print(r3(bt_tab), row.names = FALSE)),
  "", "2021-2026 failures, each report before failure (p_* = % of banks at or below):",
  capture.output(print(transform(r3(fr), credit_hidden = round(credit_hidden / 1000, 1), ASSET = round(ASSET / 1e6, 2)),
                       row.names = FALSE)),
  "", "FAILED BANKS 2000-2026 (FAILURE with an FDIC loss estimate, last report within 200 days of failure). Median [IQR].",
  "cost_per_serious = FDIC loss / (90+ and nonaccrual) at the last report; unshown = FDIC loss + reported equity;",
  "nco8_per_serious = charge-offs in the last 8 quarters / serious loans 8 quarters before failure;",
  "*_share_found = our hidden loss / unshown; overshoot = banks where our total hidden loss exceeds unshown.",
  capture.output(print(fail_cal, row.names = FALSE)))
writeLines(txt, file.path(DIR, "score.txt"))
cat(txt, sep = "\n")
