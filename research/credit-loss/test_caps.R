# Offline tests of caps.R on hand-built fixtures with hand-computed answers.
#   Rscript research/credit-loss/test_caps.R
source("research/credit-loss/rates.R")
source("research/credit-loss/caps.R")
n_fail <- 0L
expect <- function(ok, label) {
  cat(if (isTRUE(ok)) "  ok  " else "  FAIL", label, "\n")
  if (!isTRUE(ok)) n_fail <<- n_fail + 1L
}
near <- function(a, b) isTRUE(all.equal(a, b, tolerance = 1e-9))

# ---- cl_cap_oos: p90 of the yearly values known by each row's quarter --------
yearly <- data.frame(year = 2001:2004, L = c(0.5, 1.0, 2.0, 4.0), known_qi = c(10L, 14L, 18L, 22L))
cap <- cl_cap_oos(yearly, row_qi = c(9L, 13L, 14L, 18L, 30L), min_years = 2, fallback = 1)
# qi 9: nothing known; 13: one year (< 2) -> fallback 1;
# 14: {0.5, 1.0} -> p90 = 0.5 + 0.9 * 0.5 = 0.95; 18: {0.5, 1, 2} -> 1 + 0.8 * 1 = 1.8;
# 30: {0.5, 1, 2, 4} -> 2 + 0.7 * 2 = 3.4
expect(near(cap, c(1, 1, 0.95, 1.8, 3.4)), "cap uses only years known by the row's quarter, fallback below min_years")
expect(near(cl_cap_oos(yearly[c(2, 1, 4, 3), ], c(14L, 30L), min_years = 2, fallback = 1), c(0.95, 3.4)),
       "cap does not depend on the row order of the yearly table")
expect(near(cl_cap_oos(transform(yearly, L = c(0.5, NA, 2, 4)), 18L, min_years = 2, fallback = 1), 0.5 + 0.9 * 1.5),
       "an NA year is skipped, not counted")

# ---- cl_ind_yearly: industry loss rate per year, and when it is known --------
# Bank 1 at qi 1-4, bank 2 at qi 1-2. Year 2001 (rows 1, 2, 5; row 6 has
# nothing in it): r = rn 3 / rd 15 = 0.2; L = lf 6 / (ls 10 + 0.2 x lp 20) = 6 / 14.
# Year 2002 (qi 3-4): row 4 has no outcome (f NA) and is left out:
# r = 1 / 5 = 0.2, L = 3 / (5 + 0.2 x 5) = 0.5. Known at qi 2 + H, qi 4 + H.
ct <- data.frame(rn = c(2, 0, 1, 0, 1, 0), rd = c(10, 0, 5, 0, 5, 0),
                 lf = c(4, 2, 3, 0, 0, 0), ls = c(6, 4, 5, 0, 0, 0), lp = c(10, 10, 5, 0, 0, 0),
                 f = c(4, 2, 3, NA, 0, 0))
ct$rn[4] <- 0
qi <- c(1L, 2L, 3L, 4L, 1L, 2L); year <- c(2001L, 2001L, 2002L, 2002L, 2001L, 2001L)
yl <- cl_ind_yearly(ct, qi, year, ln = rep(100, 6), H = 4L, min_rows = 1L)
expect(identical(yl$year, c(2001L, 2002L)) && identical(yl$known_qi, c(6L, 7L)),
       "a year is known H quarters after its last quarter with an outcome")
expect(near(yl$L, c(6 / 14, 0.5)), "yearly L = charge-offs / (serious + yearly roll x 30-89), all banks summed")
expect(is.na(cl_ind_yearly(ct, qi, year, ln = rep(100, 6), H = 4L, min_rows = 3L)$L[2]),
       "a year with fewer usable rows than min_rows gets NA")

# ---- cl_el_variant: cap, then the thin-history rule -------------------------
# Rows: (1) long history, L 3 above every cap; (2) long history, L 0.5;
# (3) thin (n 5), L 2; (4) no history (L NA); (5) negative L floors at 0.
own <- data.frame(L = c(3, 0.5, 2, NA, -0.2), base = c(10, 10, 10, 10, 10), n = c(40, 40, 5, 0, 40))
ind <- data.frame(L = c(1.5, 1.5, 0.4, 0.4, 0.4), base = c(20, 20, 20, 20, 20))
expect(near(cl_el_variant(own, ind, cap = 1, thin = "own"), c(10, 5, 10, 8, 0)),
       "flat cap 1, own rate whenever there is any history")
expect(near(cl_el_variant(own, ind, cap = c(2, 2, 2, 2, 2), thin = "industry"), c(20, 5, 8, 8, 0)),
       "per-row cap; thin history (n < 20) takes the industry class rate")
expect(near(cl_el_variant(own, ind, cap = Inf, thin = "own"), c(30, 5, 20, 8, 0)),
       "no cap")
expect(near(cl_el_variant(own, ind, cap = 1, thin = "industry", n_full = 41), c(20, 20, 8, 8, 8)),
       "n_full sets where thin history starts; the industry rate is capped too")

if (n_fail) stop(n_fail, " test(s) failed") else cat("all passed\n")
