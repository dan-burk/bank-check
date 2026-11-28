# Failure labels and ranking helpers shared by score.R and regimes.R, so
# both backtests use one definition (the research/backtest conventions).

suppressPackageStartupMessages(library(nanoparquet))

UFB <- 29566L
# United Fidelity Bank, fsb failed on 2026-11-27, after the failures list in
# raw was pulled (and it is not yet in the FDIC API's list on 2026-11-28).
# Hand-entered from the FDIC announcement: estimated loss $1.83B.
UFB_EVENT <- data.frame(CERT = UFB, NAME = "UNITED FIDELITY BANK, FSB", fail_date = as.Date("2026-11-27"),
                        RESTYPE = "FAILURE", COST = 1830000, QBFASSET = 5915500)
PUB_LAG <- 45; HORIZON <- 365   # report public 45 days after quarter end; "fails within a year" after that

# FAILURE + open-bank ASSISTANCE from `from`, plus UFB. Stops if the date
# format changes (spec trap 14) or once the list has UFB (drop UFB_EVENT then).
cl_fail_events <- function(from = as.Date("1984-01-01"), path = "pipeline/out/raw/failures.parquet") {
  fl <- as.data.frame(read_parquet(path))
  fl$fail_date <- as.Date(fl$FAILDATE, "%m/%d/%Y")
  stopifnot(!anyNA(fl$fail_date), !UFB %in% fl$CERT)
  fl <- fl[fl$RESTYPE %in% c("FAILURE", "ASSISTANCE") & fl$fail_date >= from,
           c("CERT", "NAME", "fail_date", "RESTYPE", "COST", "QBFASSET")]
  fl$CERT <- as.integer(fl$CERT)
  rbind(fl, UFB_EVENT)
}

# Label each bank-quarter row of x (CERT, RISDATE): y = fails within
# HORIZON days after the report is public; gone = failed before it was
# public (drop those rows: the report could not have warned anyone).
cl_label <- function(x, fl) {
  qend <- as.Date(as.character(x$RISDATE), "%Y%m%d"); pub <- qend + PUB_LAG
  y <- gone <- rep(FALSE, nrow(x))
  rows <- split(seq_len(nrow(x)), x$CERT)
  for (i in seq_len(nrow(fl))) {
    ix <- rows[[as.character(fl$CERT[i])]]; if (is.null(ix)) next
    fd <- fl$fail_date[i]
    gone[ix] <- gone[ix] | (fd > qend[ix] & fd <= pub[ix])
    y[ix] <- y[ix] | (fd > pub[ix] & fd <= pub[ix] + HORIZON)
  }
  data.frame(pub = pub, y = y, gone = gone)
}

# Share of banks in the quarter at or below this value: small = worst. NA stays NA.
pct_worst <- function(v, q) ave(v, q, FUN = function(r) rank(r, ties.method = "max", na.last = "keep") / sum(!is.na(r)))

# AUC from within-quarter percentiles (small = risky): Mann-Whitney, ties half
auc <- function(p, y) {
  r <- rank(-p); n1 <- sum(y); n0 <- sum(!y)
  (sum(r[y]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}

# AUC with a 90% range from resampling the failed banks (their pre-failure
# rows move together), as in research/backtest. u = for each failing
# bank-quarter, the share of non-failing bank-quarters ranked safer.
auc_boot <- function(p, y, cert, n_boot = 500, seed = 20261128) {
  pn <- sort(p[!y]); x <- p[y]
  hi <- findInterval(x, pn)                       # negatives with p <= x
  lo <- findInterval(x, pn, left.open = TRUE)     # negatives with p <  x
  u <- (length(pn) - hi + 0.5 * (hi - lo)) / length(pn)   # p > x (safer), ties half
  f <- factor(cert[y]); nb <- nlevels(f)
  su <- as.numeric(tapply(u, f, sum)); cnt <- tabulate(f, nb)
  set.seed(seed)
  bm <- matrix(sample.int(nb, nb * n_boot, replace = TRUE), nb)
  boot <- colSums(matrix(su[bm], nb)) / colSums(matrix(cnt[bm], nb))
  c(auc = mean(u), lo90 = unname(quantile(boot, 0.05)), hi90 = unname(quantile(boot, 0.95)))
}
