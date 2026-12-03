# Step 2: out of sample. At each as-of quarter T, every model predicts the
# bank's net charge-offs over the next H quarters from rates built only on
# outcomes known at T (rates.R), and we compare with what happened.
# Same banks and quarters for every model. Run after calibrate.R:
#   Rscript research/credit-loss/oos.R
# Writes oos.txt here, out/oos_*.csv and out/el_default.rds (score.R).

source("research/credit-loss/load.R")
source("research/credit-loss/rates.R")
options(width = 200)
DIR <- "research/credit-loss"
d <- readRDS(file.path(DIR, "out", "panel.rds"))

EVAL_FROM <- 2003   # as-of years: 30-89 days past due is reported from 2001 Q1 (calibrate.txt), plus 2 years of history
MIN_LN    <- 5000   # $K: banks with under $5M of loans are left out of the error metrics
PERIODS <- list(`all 2003-2024` = c(EVAL_FROM, 2100),
                `calm 2003-2006` = c(2003, 2006), `stress 2007-2010` = c(2007, 2010),
                `calm 2011-2019` = c(2011, 2019), `2020-2024` = c(2020, 2024))
MODELS <- names(CL_MODELS)
# Settings tested: horizon, trend weight (0 = long-run average only,
# 1 = last K quarters only), cap on the loss rate (p90 = cap B per class,
# the default; flat = L <= 1)
GRID <- expand.grid(H = c(4L, 8L), w = c(0, 0.5, 1), CAP = c("p90", "flat"), stringsAsFactors = FALSE)
is_default <- function(g) with(CL_PARAMS, g$H == H & g$w == w & g$CAP == CAP)
DEFAULT <- is_default(GRID)
stopifnot(sum(DEFAULT) == 1)

# Error metrics for one set of rows. bp = basis points of the bank's loans.
metrics <- function(m, k, model) {
  pr <- m[[model]][k]; ac <- m$actual[k]; ln <- m$ln[k]
  e <- (pr - ac) / ln * 1e4
  data.frame(model = model, bank_qtrs = sum(k),
             agg_bias = sum(pr) / sum(ac) - 1,             # dollar-weighted: +0.10 = 10% too high
             mean_bias_bp = mean(e),                        # each bank equal
             mae_bp = mean(abs(e)), median_ae_bp = median(abs(e)),
             rank_corr = cor(pr / ln, ac / ln, method = "spearman"))
}

run <- function(g) {
  m <- cl_models(d, modifyList(CL_PARAMS, as.list(g)))
  y <- m$RISDATE %/% 10000
  m$eval <- y >= EVAL_FROM & !is.na(m$actual) & m$ln >= MIN_LN & complete.cases(m[MODELS])
  per <- do.call(rbind, lapply(names(PERIODS), function(pn) {
    k <- m$eval & y >= PERIODS[[pn]][1] & y <= PERIODS[[pn]][2]
    cbind(g, period = pn, do.call(rbind, lapply(MODELS, function(mm) metrics(m, k, mm))), row.names = NULL)
  }))
  # Where the blend matters: banks with under N_FULL quarters of history (z < 1)
  k <- m$eval & m$z < 1
  per <- rbind(per, cbind(g, period = "thin history (z < 1)",
                          do.call(rbind, lapply(MODELS, function(mm) metrics(m, k, mm))), row.names = NULL))
  yr <- do.call(rbind, lapply(sort(unique(y[m$eval])), function(yy) {   # MAE per as-of year
    k <- m$eval & y == yy
    cbind(g, year = yy, t(sapply(MODELS, function(mm) mean(abs(m[[mm]][k] - m$actual[k]) / m$ln[k]) * 1e4)),
          row.names = NULL)
  }))
  agg <- aggregate(m[m$eval, c("actual", MODELS, "ln")], list(RISDATE = m$RISDATE[m$eval]), sum)
  # the full frame (1.7M rows) only for the default settings: 12 of them do not fit in memory
  if (is_default(g)) saveRDS(m, file.path(DIR, "out", "el_default.rds"))   # for score.R
  list(per = per, yr = yr, agg = cbind(g, agg, row.names = NULL), n_eval = sum(m$eval),
       eval_range = range(m$RISDATE[m$eval]))
}

t0 <- Sys.time()
res <- lapply(seq_len(nrow(GRID)), function(i) run(GRID[i, ]))
per <- do.call(rbind, lapply(res, `[[`, "per"))
yrs <- do.call(rbind, lapply(res, `[[`, "yr"))
agg <- do.call(rbind, lapply(res, `[[`, "agg"))
write.csv(per, file.path(DIR, "out", "oos_metrics.csv"), row.names = FALSE)
write.csv(yrs, file.path(DIR, "out", "oos_mae_by_year.csv"), row.names = FALSE)
write.csv(agg, file.path(DIR, "out", "oos_industry_by_quarter.csv"), row.names = FALSE)
ev <- res[[which(DEFAULT)]]

# Wins: in how many as-of years each model had the lowest MAE, and how often
# it beat Daniel's structure (blend_tot), at each setting
wins <- do.call(rbind, lapply(split(yrs, list(yrs$H, yrs$w, yrs$CAP)), function(y) {
  mm <- as.matrix(y[MODELS])
  data.frame(y[1, c("H", "w", "CAP")], model = MODELS, years = nrow(y),
             best_in_years = tabulate(apply(mm, 1, which.min), length(MODELS)),
             beats_blend_tot_in_years = colSums(mm < mm[, "blend_tot"]), row.names = NULL)
}))
write.csv(wins, file.path(DIR, "out", "oos_wins.csv"), row.names = FALSE)

r3 <- function(x) { for (v in names(x)) if (is.double(x[[v]])) x[[v]] <- round(x[[v]], 3); x }
sel <- function(H, w, cap) per[per$H == H & per$w == w & per$CAP == cap, -(1:3)]
allp <- per[per$period == "all 2003-2024", c("H", "w", "CAP", "model", "agg_bias", "mae_bp", "rank_corr")]
Hd <- CL_PARAMS$H
wd <- wins[wins$H == Hd, ]
txt <- c(sprintf("Out-of-sample test, as-of quarters %d..%d, banks with >= $%dK of loans and every model defined: %d bank-quarters (H = %d). %d settings, %.0f s.",
                 ev$eval_range[1], ev$eval_range[2], MIN_LN, ev$n_eval, Hd, nrow(GRID),
                 as.numeric(difftime(Sys.time(), t0, units = "secs"))),
  "agg_bias = sum(predicted) / sum(actual) - 1 (dollar-weighted). mean_bias_bp, mae_bp, median_ae_bp: (predicted - actual) / loans,",
  "in basis points, each bank-quarter equal. rank_corr: Spearman, predicted vs actual loss rate across banks.",
  "CAP: p90 = per class, the class's industry p90 of yearly loss rates known at the date (1 if < 3 years); flat = L <= 1.",
  "Models:", paste0("  ", MODELS, ": ", CL_MODELS),
  "", sprintf("BY PERIOD, default settings (H = %d quarters, w = %.1f, CAP = %s):", Hd, CL_PARAMS$w, CL_PARAMS$CAP),
  capture.output(print(r3(sel(Hd, CL_PARAMS$w, CL_PARAMS$CAP)), row.names = FALSE)),
  "", "BY PERIOD, H = 4, w = 0.5, CAP = flat (cap until Dec 2):", capture.output(print(r3(sel(4, 0.5, "flat")), row.names = FALSE)),
  "", "BY PERIOD, H = 8, w = 0.5, CAP = flat (default until Dec 2):", capture.output(print(r3(sel(8, 0.5, "flat")), row.names = FALSE)),
  "", "ALL SETTINGS, all years:",
  capture.output(print(r3(allp[order(allp$H, allp$model, allp$CAP, allp$w), ]), row.names = FALSE)),
  "", sprintf("YEAR-BY-YEAR WINS at H = %d (lowest MAE in an as-of year; years beating blend_tot):", Hd),
  capture.output(print(wd[order(wd$CAP, wd$w, -wd$best_in_years), ], row.names = FALSE)))
writeLines(txt, file.path(DIR, "oos.txt"))
cat(txt, sep = "\n")
