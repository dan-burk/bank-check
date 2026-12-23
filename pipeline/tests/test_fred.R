# sources/fred.R: parsing, the pull check, the revision diff
d <- function(x) as.Date(x)

txt <- "observation_date,DGS10\n2024-01-02,4.00\n2024-01-03,\n2024-01-04,.\n2024-01-05,4.10\n"
p <- parse_fred(txt, "DGS10")
expect(nrow(p) == 4 && identical(p$value, c(4, NA, NA, 4.1)),
       "blank and '.' parse to NA, never 0")
expect_error(parse_fred("DATE,DGS10\n2024-01-02,4\n", "DGS10"), "unexpected header",
             "a changed header fails")
expect_error(parse_fred("observation_date,DGS10\n2024-01-02,n/a\n", "DGS10"), "did not parse",
             "a non-numeric value fails")

# Freddie Mac PMMS_history.csv: m/d/yyyy dates, some rows quoted, CRLF,
# short trailing rows. Weeks where the column is blank are dropped.
pm <- paste0("date,pmms30,pmms30p,pmms15,pmms15p\r\n",
             "4/2/1971,7.33, ,,\r\n",
             "8/30/1991,9.30, ,8.80,\r\n",
             "\"12/17/2026\",\"7.15\",\"\",\"6.55\"\r\n")
p30 <- parse_pmms(pm, "pmms30")
expect(identical(p30$date, d(c("1971-04-02", "1991-08-30", "2026-12-17"))) &&
         identical(p30$value, c(7.33, 9.30, 7.15)),
       "PMMS: m/d/yyyy dates, quoted and unquoted rows parse")
p15 <- parse_pmms(pm, "pmms15")
expect(identical(p15$date, d(c("1991-08-30", "2026-12-17"))) &&
         identical(p15$value, c(8.80, 6.55)),
       "PMMS: only weeks where the series has a value are kept")
expect_error(parse_pmms("Date,pmms30\r\n4/2/1971,7.33\r\n", "pmms30"), "unexpected header",
             "PMMS: a changed header fails")
expect_error(parse_pmms("date,pmms30\r\n4/2/1971,n/a\r\n", "pmms30"), "did not parse",
             "PMMS: a non-numeric value fails")
expect_error(parse_pmms("date,pmms30\r\n1971-04-02,7.33\r\n", "pmms30"), "did not parse",
             "PMMS: a changed date format fails")
expect_error(parse_pmms("date,pmms30,pmms15\r\n4/2/1971,7.33,\r\n1971-04-09,7.31,\r\n", "pmms15"),
             "did not parse", "PMMS: a bad date fails even where this series is blank")

today <- d("2024-01-08")
expect(check_fred(p, NULL, "DGS10", 7, today), "a good pull passes")
expect_error(check_fred(p, NULL, "DGS10", 2, today), "older than",
             "a series that stopped updating fails (FRED never refreshing)")
bad <- p; bad$value[1] <- 40
expect_error(check_fred(bad, NULL, "DGS10", 7, today), "outside", "a value above 25% fails")
expect_error(check_fred(p[c(1, 1, 4), ], NULL, "DGS10", 7, today), "duplicate",
             "duplicate dates fail")
old <- data.frame(date = seq(d("2023-12-01"), by = "day", length.out = 10), value = 4)
expect_error(check_fred(p, old, "DGS10", 7, today), "shrank", "history losing > 5 rows fails")
expect_error(check_fred(p[2:3, ], NULL, "DGS10", 7, today), "no observations",
             "an all-NA series fails")

old <- data.frame(date = d(c("2024-01-01", "2024-01-02", "2024-01-03")),
                  value = c(3.9, 4.0, 4.05))
r <- diff_fred(old, p, "DGS10", "seen")
# 01-01 dropped, 01-02 unchanged, 01-03 4.05 -> NA; 01-04/05 are new, not revisions
expect(nrow(r) == 2 && identical(r$date, c("2024-01-01", "2024-01-03")) &&
         identical(r$new, c("absent", "")) && identical(r$old, c("3.9", "4.05")),
       "diff logs changed and dropped dates, not new ones")
expect(is.null(diff_fred(old, old, "DGS10", "seen")), "no changes -> no revisions")
expect(is.null(diff_fred(NULL, p, "DGS10", "seen")), "first pull -> no revisions")
