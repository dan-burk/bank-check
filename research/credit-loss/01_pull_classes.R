# One-off research pull: past-due, nonaccrual and charge-offs BY LOAN
# CLASS, every bank, every quarter 1984 on. These fields are not in the
# pipeline's raw files (RAW_FIELDS has only the totals P3LNLS, P9LNLS,
# NALNLS, NTLNLSQ), so this study fetches them once into a gitignored
# cache. If the method is adopted, the fields belong in RESEARCH_NEEDS
# (pipeline/sources/fdic.R) and this script goes away
# (docs/specs/credit-loss.md, "Data").
#
# Reuses the pipeline's transport unchanged: pull_quarter() pages past the
# 10k cap and checks the row count; pipeline/R/http.R keeps >= 2 s between
# requests and retries 10/30/90 s, then stops. One request per quarter
# page, never per bank. Resumable: a quarter already on disk is skipped.
#   Rscript research/credit-loss/01_pull_classes.R
# Writes research/credit-loss/out/cache/class.YYYYMMDD.parquet.

suppressPackageStartupMessages(library(nanoparquet))
source("app/R/api.R")
source("pipeline/R/http.R")
source("pipeline/sources/fdic.R")

# Classes (Call Report RC-C / RC-N / RI-B): construction, multifamily,
# nonfarm nonresidential, 1-4 family residential (incl. home equity lines),
# farmland, farm production, C&I, consumer (cards + auto + other).
CL_CLASSES <- c("RECONS", "REMULT", "RENRES", "RERES", "REAG", "AG", "CI", "CON")
CL_PULL <- c("CERT", "RISDATE",
             paste0("LN", CL_CLASSES),   # total loans: raw LNLSGR
             as.vector(outer(c("P3", "P9", "NA"), c("LNLS", CL_CLASSES), paste0)),
             # quarterly net charge-offs where the API has a Q field
             "NTLNLSQ", "NTREQ", "NTRERESQ", "NTREAGQ", "NTREFORQ", "NTAGQ", "NTCIQ", "NTCONQ",
             # no Q field for these three: year-to-date only (02_panel.R checks
             # the differenced quarters against NTREQ minus the Q classes)
             "NTRECONS", "NTREMULT", "NTRENRES", "NTRE")
RAW_FIELDS <- paste(CL_PULL, collapse = ",")   # pull_quarter() reads this global

out <- "research/credit-loss/out/cache"
dir.create(out, recursive = TRUE, showWarnings = FALSE)
raw_q <- sub("^risdate\\.([0-9]{8})\\.parquet$", "\\1",
             list.files("pipeline/out/raw", pattern = "^risdate\\.[0-9]{8}\\.parquet$"))
quarters <- sort(as.integer(raw_q), decreasing = TRUE)   # the quarters raw has
t0 <- Sys.time()
for (rd in quarters) {
  f <- file.path(out, sprintf("class.%d.parquet", rd))
  if (file.exists(f)) next
  df <- pull_quarter(rd)
  if (is.null(df)) stop("Quarter ", rd, " came back empty")
  miss <- setdiff(CL_PULL, names(df))
  for (v in miss) df[[v]] <- NA_real_          # the API drops a field no bank reported
  write_parquet(df[CL_PULL], f)
  message(sprintf("%d: %d banks, %d fields absent, %.0f s elapsed", rd, nrow(df),
                  length(miss), as.numeric(difftime(Sys.time(), t0, units = "secs"))))
}
message("requests: ", .n_requests)
