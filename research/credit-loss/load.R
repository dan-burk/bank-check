# The credit-quality panel: one row per (CERT, quarter) from a bank's first
# to its last filing (a quarter it skipped is an all-NA row, so "k quarters
# later" is always k rows down). Reads pipeline/out/raw (the pipeline's raw
# quarters) and out/cache (01_pull_classes.R). Fetches nothing. $ thousands.
#
# Per loan class c, four columns: ln_c (balance), p3_c (30-89 days past due,
# still accruing), s_c ("serious": 90+ days past due still accruing PLUS
# nonaccrual), nco_c (net charge-offs in the quarter). Call Report RC-C,
# RC-N columns A / B / C (a loan sits in at most one), RI-B.
#
#   class  balance   past due / nonaccrual       net charge-offs (quarter)
#   cons   LNRECONS  P3/P9/NA RECONS              NTRECONS  year-to-date, differenced*
#   mult   LNREMULT  P3/P9/NA REMULT              NTREMULT  year-to-date, differenced*
#   nres   LNRENRES  P3/P9/NA RENRES              NTRENRES  year-to-date, differenced*
#   res    LNRERES   P3/P9/NA RERES  (1-4 family, incl. home equity lines)  NTRERESQ
#   farm   LNREAG    P3/P9/NA REAG   (farmland)   NTREAGQ
#   ci     LNCI      P3/P9/NA CI                  NTCIQ
#   con    LNCON     P3/P9/NA CON (cards, auto, other)  NTCONQ
#   other  total minus the seven: farm production loans (their past-due
#          lines are filed by only ~80 large banks), leases, loans to
#          depositories and governments, foreign-office real estate, other.
#   tot    LNLSGR    P3LNLS, P9LNLS + NALNLS      NTLNLSQ
#
# * The API has no quarterly field for these three, so the quarter is the
#   year-to-date figure minus the previous quarter's (Q1: the YTD itself).
#   CLAUDE.md bans this for the app because restatements break it, so here
#   it is checked: the three must sum to NTREQ - NTRERESQ - NTREAGQ -
#   NTREFORQ, all quarterly fields. A bank-quarter that misses by more than
#   $5K gets NA for the three and for "other" (counted in cl_checks).

suppressPackageStartupMessages(library(nanoparquet))

CL_CLASS <- c("cons", "mult", "nres", "res", "farm", "ci", "con", "other")
CL_CLASS_LABEL <- c(cons = "Construction", mult = "Multifamily", nres = "Nonfarm nonres. CRE",
                    res = "1-4 family residential", farm = "Farmland", ci = "C&I",
                    con = "Consumer", other = "Other (farm prod., leases, ...)", tot = "All loans")
CL_FIELD <- c(cons = "RECONS", mult = "REMULT", nres = "RENRES", res = "RERES",
              farm = "REAG", ci = "CI", con = "CON")
CL_RAW <- c("CERT", "RISDATE", "ASSET", "EQTOT", "RBCT1J", "LNLSGR", "LNATRES", "ELNATQ")
CL_TOL <- 5   # $K: YTD-differencing check tolerance (rounding)

cl_read <- function(f, cols) {
  have <- read_parquet_schema(f)$name
  d <- as.data.frame(read_parquet(f, col_select = intersect(cols, have)))
  for (v in setdiff(cols, names(d))) d[[v]] <- NA
  d <- d[cols]
  d$CERT <- as.integer(d$CERT); d$RISDATE <- as.integer(d$RISDATE)
  for (v in cols[-(1:2)]) d[[v]] <- as.numeric(d[[v]])
  d
}

cl_load_panel <- function(raw_dir = "pipeline/out/raw", cache_dir = "research/credit-loss/out/cache") {
  qs <- sort(as.integer(sub("^class\\.([0-9]{8})\\.parquet$", "\\1",
                            list.files(cache_dir, pattern = "^class\\.[0-9]{8}\\.parquet$"))))
  ccols <- c("CERT", "RISDATE", paste0("LN", CL_FIELD),
             as.vector(outer(c("P3", "P9", "NA"), c("LNLS", CL_FIELD), paste0)),
             "NTLNLSQ", "NTREQ", "NTRERESQ", "NTREAGQ", "NTREFORQ", "NTCIQ", "NTCONQ",
             "NTRECONS", "NTREMULT", "NTRENRES")
  rd <- function(q) {
    a <- cl_read(file.path(cache_dir, sprintf("class.%d.parquet", q)), ccols)
    b <- cl_read(file.path(raw_dir, sprintf("risdate.%d.parquet", q)), CL_RAW)
    if (!setequal(a$CERT, b$CERT)) stop("raw and class cache disagree on filers in ", q)
    cbind(a, b[match(a$CERT, b$CERT), CL_RAW[-(1:2)]])
  }
  p <- do.call(rbind, lapply(qs, rd))
  p$qi <- match(p$RISDATE, qs)

  # Full grid per bank, first to last filing
  span <- aggregate(qi ~ CERT, p, function(x) c(min(x), max(x)))
  span <- data.frame(CERT = span$CERT, lo = span$qi[, 1], hi = span$qi[, 2])
  g <- data.frame(CERT = rep(span$CERT, span$hi - span$lo + 1L),
                  qi = unlist(Map(seq, span$lo, span$hi)))
  g <- g[order(g$CERT, g$qi), ]
  m <- match(paste(g$CERT, g$qi), paste(p$CERT, p$qi))
  d <- cbind(g, p[m, setdiff(names(p), c("CERT", "qi"))])
  d$RISDATE <- qs[d$qi]
  d$filed <- !is.na(m)
  rownames(d) <- NULL
  same_bank_prev <- c(FALSE, d$CERT[-1] == d$CERT[-nrow(d)])

  # Quarterly charge-offs for the three YTD-only classes
  q1 <- d$RISDATE %% 10000 == 331
  ytd_q <- function(v) {
    prev <- c(NA, v[-length(v)]); prev[!same_bank_prev] <- NA
    ifelse(q1, v, v - prev)
  }
  for (k in c("RECONS", "REMULT", "RENRES")) d[[paste0("q_", k)]] <- ytd_q(d[[paste0("NT", k)]])
  fq <- ifelse(is.na(d$NTREFORQ), 0, d$NTREFORQ)   # only foreign-office (031) filers report it
  cre3_q <- d$NTREQ - d$NTRERESQ - d$NTREAGQ - fq
  cre3_d <- d$q_RECONS + d$q_REMULT + d$q_RENRES
  bad <- !is.na(cre3_q) & !is.na(cre3_d) & abs(cre3_q - cre3_d) > CL_TOL
  for (k in c("RECONS", "REMULT", "RENRES")) d[[paste0("q_", k)]][bad] <- NA

  out <- d[c("CERT", "qi", "RISDATE", "filed", CL_RAW[-(1:2)])]
  for (c in names(CL_FIELD)) {
    f <- CL_FIELD[[c]]
    out[[paste0("ln_", c)]] <- d[[paste0("LN", f)]]
    out[[paste0("p3_", c)]] <- d[[paste0("P3", f)]]
    out[[paste0("s_", c)]]  <- d[[paste0("P9", f)]] + d[[paste0("NA", f)]]
    out[[paste0("nco_", c)]] <- switch(c, cons = d$q_RECONS, mult = d$q_REMULT, nres = d$q_RENRES,
                                       res = d$NTRERESQ, farm = d$NTREAGQ, ci = d$NTCIQ, con = d$NTCONQ)
  }
  # A class the bank's form does not break out at all (farmland on the OTS
  # thrift report before 2012) is not a missing value: its loans sit in the
  # total, so they land in "other". Set its own columns to 0 only then, and
  # only when the form breaks out some other class.
  v4 <- function(c) paste0(c("ln_", "p3_", "s_", "nco_"), c)
  none <- sapply(names(CL_FIELD), function(c) rowSums(!is.na(out[v4(c)])) == 0)
  absent <- none & rowSums(!none) > 0 & !is.na(d$P3LNLS)
  for (c in names(CL_FIELD)) for (v in v4(c)) out[[v]][absent[, c]] <- 0
  out$ln_tot <- d$LNLSGR; out$p3_tot <- d$P3LNLS; out$s_tot <- d$P9LNLS + d$NALNLS
  out$nco_tot <- d$NTLNLSQ
  out$na_tot <- d$NALNLS; out$p9_tot <- d$P9LNLS   # for the rule-of-thumb reference
  seven <- setdiff(CL_CLASS, "other")
  for (v in c("ln", "p3", "s", "nco")) {
    rest <- out[[paste0(v, "_tot")]] - rowSums(as.matrix(out[paste0(v, "_", seven)]))
    # Charge-offs can be negative (recoveries); balances cannot. Past-due
    # parts add up exactly; loan balances by class can exceed LNLSGR by a
    # fraction of a percent (gross vs net of unearned income). A residual
    # below -max($5K, 2% of the total) means the parts do not fit: NA, not 0.
    tol <- if (v == "ln") pmax(CL_TOL, 0.02 * out$ln_tot) else CL_TOL
    if (v != "nco") rest[!is.na(rest) & rest < -tol] <- NA
    if (v != "nco") rest <- pmax(rest, 0)
    out[[paste0(v, "_other")]] <- rest
  }
  attr(out, "quarters") <- qs
  attr(out, "checks") <- c(ytd_checked = sum(!is.na(cre3_q) & !is.na(cre3_d)),
                           ytd_mismatch = sum(bad),
                           class_not_on_form = sum(absent),
                           other_ln_misfit = sum(is.na(out$ln_other) & !is.na(out$ln_tot)),
                           other_p3_misfit = sum(is.na(out$p3_other) & !is.na(out$p3_tot)),
                           other_s_misfit = sum(is.na(out$s_other) & !is.na(out$s_tot)))
  out
}
