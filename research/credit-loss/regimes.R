# Step 4: everything by rate / credit regime, never only pooled.
#   1. The regimes, and the data that justify their boundaries.
#   2. Out of sample by regime: predicted vs actual net charge-offs, every
#      model, with sample sizes. Two model sets: with 30-89 (2001 on) and
#      serious-only (no 30-89, so it reaches back to 1984 / 1991 by class).
#   3. Three simple adjustments for the lag, judged by rules fixed below
#      before looking at results, in the charge-off test and in the
#      failure backtest by regime.
# Run after calibrate.R (needs out/panel.rds; about 6 minutes):
#   Rscript research/credit-loss/regimes.R
# Writes regimes.txt here and out/regime_*.csv (chart.R draws them).

source("research/credit-loss/load.R")
source("research/credit-loss/rates.R")
source("research/credit-loss/labels.R")
options(width = 220)
DIR <- "research/credit-loss"
t0 <- Sys.time()
d <- readRDS(file.path(DIR, "out", "panel.rds"))
yr <- d$RISDATE %/% 10000

REG <- data.frame(name = c("1984-1991 S&L / early 90s", "1992-2006 calm", "2007-2011 GFC",
                           "2012-2019 calm, low rates", "2020-2021 COVID", "2022-2026 rising rates"),
                  from = c(1984, 1992, 2007, 2012, 2020, 2022))
reg_of <- function(year) factor(REG$name[findInterval(year, REG$from)], levels = REG$name)
MIN_LN <- 5000     # $K: banks under $5M of loans are left out of the error metrics (as oos.R)
FEW <- 20          # fewer failed banks than this: the regime's backtest numbers are anecdotes
TODAY <- as.Date("2026-11-28")

# ---- 1. Regime indicators, by year ---------------------------------------------
f <- d[d$filed, ]
fy <- f$RISDATE %/% 10000
sm <- function(v, k) sum(v[k], na.rm = TRUE)
q4 <- f$RISDATE %% 10000 == 1231
# nco_rate = the year's net charge-offs / the year's average loans
# (sum of loans over its quarters / number of quarters); shares at Q4.
share <- function(v, k) { k <- k & !is.na(v) & !is.na(f$ln_tot); if (any(k)) sm(v, k) / sm(f$ln_tot, k) else NA_real_ }
ind <- do.call(rbind, lapply(sort(unique(fy)), function(y) {
  k <- fy == y; k4 <- k & q4
  kn <- k & !is.na(f$nco_tot) & !is.na(f$ln_tot)
  data.frame(year = y, banks = sum(k4),
             nco_rate = sm(f$nco_tot, kn) / (sm(f$ln_tot, kn) / length(unique(f$RISDATE[kn]))),
             serious_share = share(f$s_tot, k4), p3_share = share(f$p3_tot, k4))
}))
fl <- cl_fail_events(from = as.Date("1984-01-01"))
fy_fail <- as.integer(format(fl$fail_date, "%Y"))
ind$failures <- as.integer(table(factor(fy_fail, levels = ind$year)))
fred <- function(s) { x <- read.csv(sprintf("pipeline/out/raw/fred.%s.csv", s)); x$value <- suppressWarnings(as.numeric(x$value))
  tapply(x$value, substr(x$date, 1, 4), mean, na.rm = TRUE) }
t10 <- fred("DGS10"); ind$t10 <- as.numeric(t10[as.character(ind$year)])
ind$t10_change <- c(NA, diff(ind$t10))
ind$regime <- reg_of(ind$year)
write.csv(ind, file.path(DIR, "out", "regime_indicators.csv"), row.names = FALSE)
rm(f)

# ---- 2. Models, out of sample --------------------------------------------------
MODELS <- names(CL_MODELS)
KEEP <- c("CERT", "RISDATE", "ln", "s", "p3", "actual", "z", MODELS)
# Pinned to the settings of this study (Nov 28: H = 8, flat cap L <= 1), not
# the Dec 2 defaults, so regimes.txt stays reproducible.
REG_PARAMS <- modifyList(CL_PARAMS, list(H = 8L, CAP = "flat"))
run <- function(p) { m <- cl_models(d, modifyList(REG_PARAMS, p)); m <- m[KEEP]; gc(); m }
full8  <- run(list())                            # with 30-89, H = 8 (the chosen settings)
sonly8 <- run(list(p3 = FALSE))                  # serious-only, H = 8
full4  <- run(list(H = 4L))                      # with 30-89, H = 4: two more years of 2022+ outcomes
rec8   <- run(list(w = 1, K = 4L))[c("CERT", "RISDATE", "bank_cls")]   # adjustment A1
rec4   <- run(list(H = 4L, w = 1, K = 4L))[c("CERT", "RISDATE", "bank_cls")]
stopifnot(identical(full8$CERT, d$CERT), identical(rec8$RISDATE, d$RISDATE))
t_models <- Sys.time()

# Adjustments for the lag, on the chosen model (own rates by class).
#   A1 recent:   only the last 4 known quarters (w = 1, K = 4), instead of
#                half last-8 / half all history.
#   A2 run-rate: expected loss at least what the bank is charging off now:
#                EL >= (H / 4) x net charge-offs of the last 4 quarters.
#   A3 jump:     when serious loans have at least doubled in 4 quarters and
#                are >= 2% of loans, expected loss is at least half of them
#                (EL >= 0.5 x serious). 0.5 is below what all banks charged
#                off per $ of serious loans in 1989-91 (0.65-1.0,
#                calibrate.txt), so it is not tuned on 2007-10 or later.
JUMP_X <- 2; JUMP_MIN <- 0.02; JUMP_L <- 0.5
adjust <- function(el, H) {
  nco4 <- d$nco_tot + lead_k(d$nco_tot, d$CERT, -1) + lead_k(d$nco_tot, d$CERT, -2) + lead_k(d$nco_tot, d$CERT, -3)
  s_prev <- lead_k(d$s_tot, d$CERT, -4)
  jump <- !is.na(s_prev) & !is.na(d$s_tot) & !is.na(d$ln_tot) &
    d$s_tot >= JUMP_X * s_prev & d$s_tot >= JUMP_MIN * d$ln_tot
  # an adjustment only raises a defined estimate; it never fills an NA
  list(runrate = ifelse(is.na(el), NA, pmax(el, (H / 4) * pmax(nco4, 0), na.rm = TRUE)),
       jump = ifelse(is.na(el), NA, ifelse(jump, pmax(el, JUMP_L * d$s_tot), el)),
       jump_flag = jump)
}
a8 <- adjust(full8$bank_cls, 8); a4 <- adjust(full4$bank_cls, 4)
full8$A1_recent <- rec8$bank_cls;  full8$A2_runrate <- a8$runrate; full8$A3_jump <- a8$jump
full4$A1_recent <- rec4$bank_cls;  full4$A2_runrate <- a4$runrate; full4$A3_jump <- a4$jump
rm(rec8, rec4); gc()

# Metrics per regime (by the quarter the prediction is made; its 4-8
# quarter outcome can run into the next regime). bp = basis points of loans.
oos_by_regime <- function(m, models, from_year, set, extra = NULL) {
  y <- m$RISDATE %/% 10000
  ok <- !is.na(m$actual) & m$ln >= MIN_LN & complete.cases(m[models]) & y >= from_year
  groups <- c(split(which(ok), reg_of(y[ok])), extra)
  do.call(rbind, lapply(names(groups), function(g) {
    k <- groups[[g]]; if (!length(k)) return(NULL)
    ac <- m$actual[k]; ln <- m$ln[k]
    do.call(rbind, lapply(models, function(mm) {
      pr <- m[[mm]][k]; e <- (pr - ac) / ln * 1e4
      data.frame(set = set, regime = g, model = mm, as_of = sprintf("%d-%d", min(m$RISDATE[k]) %/% 10000,
                 max(m$RISDATE[k]) %/% 10000), quarters = length(unique(m$RISDATE[k])),
                 banks = length(unique(m$CERT[k])), bank_qtrs = length(k),
                 actual_bp = sum(ac) / sum(ln) * 1e4, agg_bias = sum(pr) / sum(ac) - 1,
                 mean_bias_bp = mean(e), mae_bp = mean(abs(e)),
                 rank_corr = cor(pr / ln, ac / ln, method = "spearman"))
    }))
  }))
}
SO_TOT <- c("thumb", "ind_tot", "bank_tot")    # serious-only, all-loans models: from 1986
oos <- rbind(
  oos_by_regime(sonly8, SO_TOT, 1986, "serious-only, all-loans models, H=8"),
  oos_by_regime(sonly8, MODELS, 1993, "serious-only, all models, H=8"),
  oos_by_regime(full8, MODELS, 2003, "with 30-89, H=8"),
  oos_by_regime(full4, MODELS, 2003, "with 30-89, H=4"))
ADJ <- c("bank_cls", "A1_recent", "A2_runrate", "A3_jump")
# Turning point: predictions made 2006-2008, outcomes 2007-2010
turn8 <- function(m) { k <- which(m$RISDATE >= 20060331 & m$RISDATE <= 20081231 & !is.na(m$actual) &
                                    m$ln >= MIN_LN & complete.cases(m[ADJ])); setNames(list(k), "turn: as-of 2006-2008") }
oos_adj <- rbind(oos_by_regime(full8, ADJ, 2003, "adjustments, H=8", extra = turn8(full8)),
                 oos_by_regime(full4, ADJ, 2003, "adjustments, H=4", extra = turn8(full4)))
win <- do.call(rbind, lapply(split(oos, list(oos$set, oos$regime), drop = TRUE), function(o) {
  o <- o[order(o$mae_bp), ]
  data.frame(set = o$set[1], regime = o$regime[1], bank_qtrs = o$bank_qtrs[1], banks = o$banks[1],
             best = o$model[1], best_mae = o$mae_bp[1], second = o$model[2], second_mae = o$mae_bp[2],
             own_cls_mae = if ("bank_cls" %in% o$model) o$mae_bp[o$model == "bank_cls"] else NA,
             ind_cls_mae = if ("ind_cls" %in% o$model) o$mae_bp[o$model == "ind_cls"] else NA,
             blend_cls_mae = if ("blend_cls" %in% o$model) o$mae_bp[o$model == "blend_cls"] else NA)
}))
win <- win[order(win$set, match(win$regime, REG$name)), ]
# Who the dollar bias comes from: the chosen model by loan-book size
size_split <- function(m, H) {
  y <- m$RISDATE %/% 10000
  ok <- !is.na(m$actual) & m$ln >= MIN_LN & !is.na(m$bank_cls) & y >= 2003
  sz <- cut(m$ln, c(0, 1e6, 1e7, Inf), labels = c("loans < $1B", "$1-10B", "> $10B"))
  g <- split(which(ok), list(reg_of(y[ok]), sz[ok]), drop = TRUE)
  do.call(rbind, lapply(names(g), function(k) { i <- g[[k]]
    data.frame(H = H, group = k, banks = length(unique(m$CERT[i])), bank_qtrs = length(i),
               share_of_actual = sum(m$actual[i]), actual_bp = sum(m$actual[i]) / sum(m$ln[i]) * 1e4,
               agg_bias = sum(m$bank_cls[i]) / sum(m$actual[i]) - 1,
               mean_bias_bp = mean((m$bank_cls[i] - m$actual[i]) / m$ln[i]) * 1e4) }))
}
sizes <- rbind(size_split(full8, 8), size_split(full4, 4))
sizes$share_of_actual <- sizes$share_of_actual /
  ave(sizes$share_of_actual, sizes$H, sub("\\..*$", "", sizes$group), FUN = sum)
write.csv(sizes, file.path(DIR, "out", "regime_size_split.csv"), row.names = FALSE)
write.csv(oos, file.path(DIR, "out", "regime_oos.csv"), row.names = FALSE)
write.csv(oos_adj, file.path(DIR, "out", "regime_oos_adjust.csv"), row.names = FALSE)

# ---- 3. Failure backtest by regime ---------------------------------------------
hl <- as.data.frame(read_parquet("pipeline/out/marts/hidden_loss_history.parquet",
                                 col_select = c("CERT", "RISDATE", "hidden_loss")))
x <- data.frame(CERT = d$CERT, RISDATE = d$RISDATE, ASSET = d$ASSET, EQTOT = d$EQTOT, ALLL = d$LNATRES,
                filed = d$filed)
x$rate_hidden <- hl$hidden_loss[match(paste(x$CERT, x$RISDATE), paste(hl$CERT, hl$RISDATE))]
asset <- ifelse(x$ASSET > 0, x$ASSET, NA)
ch <- function(el) pmax(0, el - x$ALLL)          # credit hidden loss; NA allowance -> NA
CR <- list(cr_sonly = sonly8$bank_tot, cr_base = full8$bank_cls, cr_A1_recent = full8$A1_recent,
           cr_A2_runrate = full8$A2_runrate, cr_A3_jump = full8$A3_jump)
x$eq_ta <- x$EQTOT / asset
for (s in names(CR)) x[[s]] <- (x$EQTOT - ch(CR[[s]])) / asset
x$rate <- (x$EQTOT - x$rate_hidden) / asset
for (s in names(CR)[-1]) x[[sub("^cr_", "comb_", s)]] <- (x$EQTOT - x$rate_hidden - ch(CR[[s]])) / asset
x$jump_flag <- a8$jump_flag
rm(full4, hl); gc()
x <- x[x$filed, ]
x <- cbind(x, cl_label(x, fl))
x <- x[!x$gone & (x$y | x$pub + HORIZON <= TODAY), ]   # drop reports whose year is not over yet (unless they failed)
x$year <- x$RISDATE %/% 10000
x$regime <- reg_of(x$year)

GROUPS <- list(
  `A: reported equity vs credit (serious-only), 1986 on` = list(from = 1986, s = c("eq_ta", "cr_sonly")),
  `B: credit piece and its adjustments, 2003 on` =
    list(from = 2003, s = c("eq_ta", "cr_base", "cr_A1_recent", "cr_A2_runrate", "cr_A3_jump")),
  `C: rate vs rate + credit, 2003 on` =
    list(from = 2003, s = c("rate", "comb_base", "comb_A1_recent", "comb_A2_runrate", "comb_A3_jump")))
FLAG_AT <- 0.02
bt <- do.call(rbind, lapply(names(GROUPS), function(gn) {
  g <- GROUPS[[gn]]
  ok <- x$year >= g$from & Reduce(`&`, lapply(g$s, function(s) is.finite(x[[s]])))
  b <- x[ok, ]
  do.call(rbind, lapply(levels(droplevels(b$regime)), function(rg) {
    br <- b[b$regime == rg, ]
    if (!any(br$y)) return(NULL)
    do.call(rbind, lapply(g$s, function(s) {
      p <- pct_worst(br[[s]], br$RISDATE)
      a <- auc_boot(p, br$y, br$CERT)
      flag <- br[[s]] < FLAG_AT
      data.frame(group = gn, regime = rg, score = s,
                 as_of = sprintf("%d-%d", min(br$year), max(br$year)),
                 bank_qtrs = nrow(br), failed_banks = length(unique(br$CERT[br$y])), fail_bankqtrs = sum(br$y),
                 auc = a[["auc"]], auc_lo90 = a[["lo90"]], auc_hi90 = a[["hi90"]],
                 caught_worst5 = sum(tapply(p[br$y] <= 0.05, br$CERT[br$y], any)),
                 flag_caught = sum(tapply(flag[br$y], br$CERT[br$y], any)),
                 flag_false_bankqtrs = sum(flag & !br$y),
                 flag_false_rate = sum(flag & !br$y) / sum(!br$y),
                 note = if (length(unique(br$CERT[br$y])) < FEW) "too few failures to conclude" else "")
    }))
  }))
}))
write.csv(bt, file.path(DIR, "out", "regime_backtest.csv"), row.names = FALSE)

fl$regime <- reg_of(as.integer(format(fl$fail_date, "%Y")))   # for the event count by regime

# ---- 4. Verdict on each adjustment (rules fixed before the results) -------------
# Keep an adjustment only if, in 2022-2026, it lowers the error (MAE) at
# both H = 8 and H = 4 without raising the absolute dollar bias, and lowers
# neither AUC nor raises the false-flag rate in the backtest (group B); AND
# in every other regime it raises MAE by no more than 5% and the false-flag
# rate by no more than a quarter (plus 0.05 percentage points for noise).
R22 <- REG$name[6]
verdict <- do.call(rbind, lapply(c("A1_recent", "A2_runrate", "A3_jump"), function(a) {
  o <- function(H, rg, mm) oos_adj[oos_adj$set == sprintf("adjustments, H=%d", H) & oos_adj$regime == rg & oos_adj$model == mm, ]
  b <- function(rg, s) bt[bt$group == names(GROUPS)[2] & bt$regime == rg & bt$score == s, ]
  win22 <- all(sapply(c(8, 4), function(H) {
    x0 <- o(H, R22, "bank_cls"); x1 <- o(H, R22, a)
    nrow(x1) == 1 && x1$mae_bp < x0$mae_bp && abs(x1$agg_bias) <= abs(x0$agg_bias)
  }))
  b0 <- b(R22, "cr_base"); b1 <- b(R22, paste0("cr_", a))
  bt22 <- nrow(b1) == 1 && b1$auc >= b0$auc && b1$flag_false_rate <= b0$flag_false_rate
  others <- setdiff(unique(oos_adj$regime[oos_adj$set == "adjustments, H=8"]), c(R22, "turn: as-of 2006-2008"))
  breaks <- unlist(lapply(others, function(rg) {
    x0 <- o(8, rg, "bank_cls"); x1 <- o(8, rg, a); b0 <- b(rg, "cr_base"); b1 <- b(rg, paste0("cr_", a))
    c(if (x1$mae_bp > 1.05 * x0$mae_bp) sprintf("%s: MAE %.0f -> %.0f bp", rg, x0$mae_bp, x1$mae_bp),
      if (nrow(b1) && b1$flag_false_rate > 1.25 * b0$flag_false_rate + 0.0005)
        sprintf("%s: false flags %.2f%% -> %.2f%%", rg, 100 * b0$flag_false_rate, 100 * b1$flag_false_rate))
  }))
  data.frame(adjustment = a, wins_2022_oos = win22, no_worse_2022_backtest = bt22,
             breaks_elsewhere = if (length(breaks)) paste(breaks, collapse = "; ") else "none",
             keep = win22 && bt22 && !length(breaks))
}))
write.csv(verdict, file.path(DIR, "out", "regime_verdict.csv"), row.names = FALSE)

# ---- Write ---------------------------------------------------------------------------
r3 <- function(z) { for (v in names(z)) if (is.double(z[[v]])) z[[v]] <- round(z[[v]], 3); z }
pr <- function(z) capture.output(print(r3(z), row.names = FALSE))
txt <- c(sprintf("Regime study. Models %.0f s, total %.0f s. Regimes by the year of the report (as-of quarter).",
                 as.numeric(difftime(t_models, t0, units = "secs")), as.numeric(difftime(Sys.time(), t0, units = "secs"))),
  "", "1. INDICATORS BY YEAR (all banks summed): nco_rate = net charge-offs / average loans; serious, 30-89 = share of loans at Q4;",
  "failures = FAILURE + ASSISTANCE events in the year; t10 = 10-year Treasury, yearly average (FRED DGS10).",
  pr(ind[c("year", "regime", "banks", "nco_rate", "serious_share", "p3_share", "failures", "t10", "t10_change")]),
  "", "Failure events by regime and type (all, scored or not):", capture.output(print(table(fl$regime, fl$RESTYPE))),
  "", "2. OUT OF SAMPLE BY REGIME: predicted vs actual net charge-offs over the next H quarters.",
  "actual_bp = what was charged off, bp of loans; agg_bias = sum predicted / sum actual - 1; mae_bp = mean |error| per bank.",
  pr(oos), "", "Winner per regime and set (lowest MAE):", pr(win),
  "", "Who the dollar bias comes from: own rates by class (with 30-89), by loan-book size. share_of_actual = share of the regime's charge-offs.",
  pr(sizes[order(sizes$H, sizes$group), ]),
  "", "3. ADJUSTMENTS FOR THE LAG (on own-rates-by-class): A1 last 4 quarters only; A2 run-rate floor; A3 jump trigger.",
  pr(oos_adj),
  "", sprintf("Jump trigger fires on %d bank-quarters (%d banks) over 2003-2026.", sum(a8$jump_flag & yr >= 2003),
              length(unique(d$CERT[a8$jump_flag & yr >= 2003]))),
  "", "4. FAILURE BACKTEST BY REGIME (fail within a year after the report is public; flag = equity after hidden losses < 2% of assets).",
  sprintf("AUC with a 90%% range from resampling failed banks. Reports whose year is not over by %s are dropped unless the bank failed.", TODAY),
  pr(bt),
  "", "5. VERDICT on each adjustment (rules in regimes.R, section 4):", pr(verdict))
writeLines(txt, file.path(DIR, "regimes.txt"))
cat(txt, sep = "\n")
