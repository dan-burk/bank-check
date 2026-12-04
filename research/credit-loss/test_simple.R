# Offline tests of simple.R on hand-built panels with hand-computed answers.
#   Rscript research/credit-loss/test_simple.R
source("research/credit-loss/rates.R")
source("research/credit-loss/simple.R")
n_fail <- 0L
expect <- function(ok, label) {
  cat(if (isTRUE(ok)) "  ok  " else "  FAIL", label, "\n")
  if (!isTRUE(ok)) n_fail <<- n_fail + 1L
}
near <- function(a, b) isTRUE(all.equal(a, b, tolerance = 1e-9))
panel <- function(cert, qi, s, p3, nco, ln = 1000)
  data.frame(CERT = cert, qi = qi, s_x = s, p3_x = p3, nco_x = nco, ln_x = ln)

# ---- sr_el, F1: ratio of sums over the lookback, own history -----------------
# Bank A, qi 1-6: serious 10, 30-89 10, charge-offs 0..5. With H = 1:
# new serious N(t+1) = nco(t+1), F_1(t) = nco(t+1). At qi 6, K = 2 uses rows 4-5:
# r = (4 + 5) / 20 = 0.45; L = 9 / (20 + 0.45 x 20) = 9 / 29;
# EL = 9/29 x (10 + 0.45 x 10) = 4.5.
# Bank C has one quarter (qi 4) and no history: the industry rate for qi 4
# (rows qi 2-3, only bank A's): r = 5 / 20 = 0.25, L = 5 / 25 = 0.2, EL = 0.2 x 12.5 = 2.5.
pa <- rbind(panel(1L, 1:6, 10, 10, 0:5), panel(2L, 4L, 10, 10, 0))
el <- sr_el(pa, "x", H = 1L, K = 2L, fix = "F1")
expect(near(el[6], 4.5), "F1: ratios of sums over the last K quarters with a known outcome")
expect(near(el[7], 2.5), "no own history: the industry rate over the same window")

# ---- F0 vs F1: a quarter with a tiny denominator -------------------------------
# Bank B, qi 1-4: serious 1, 1, 100, 100; 30-89 10; charge-offs 0, 5, 5, 5. H = 1, K = 2, at qi 4
# (rows 2-3): N = 104 (row 2), 5 (row 3).
# F1: r = 109 / 20 -> 1 (capped share); L = 10 / (101 + 1 x 20) = 10 / 121; EL = 10/121 x 110.
# F0: r = mean(10.4, 0.5) -> 1; L_2 = 5 / (1 + 1 x 10), L_3 = 5 / (100 + 0.5 x 10);
#     L = mean of the two; EL = L x 110.
pb <- panel(1L, 1:4, c(1, 1, 100, 100), 10, c(0, 5, 5, 5))
expect(near(sr_el(pb, "x", 1L, 2L, "F1")[4], 1100 / 121), "F1 on a tiny-denominator quarter")
expect(near(sr_el(pb, "x", 1L, 2L, "F0")[4], (5 / 11 + 5 / 105) / 2 * 110),
       "F0: the average of each quarter's own ratio (the tiny quarter dominates)")

# ---- F2: low-bad-loan bucket ----------------------------------------------------
# Banks A (serious 1% of loans) and B together. thr = 2%. B at qi 2: serious over its
# last 2 quarters 2 / 2000 = 0.1% -> in the bucket. Bucket rate at qi 2 (H = 1, K = 2:
# rows at qi 1 under 2%: A1 and B1): r = (1 + 5) / 20 = 0.3, L = 6 / (11 + 0.3 x 20) = 6 / 17.
# EL = 6/17 x B's own base (1 + 0.5 x 10 = 6). Its own F1 rate would give 5/6 x 6 = 5.
# At thr = 0.5% bank A (1%) is not in the bucket and keeps its own 4.5 at qi 6.
pab <- rbind(panel(1L, 1:6, 10, 10, 0:5), panel(2L, 1:4, c(1, 1, 100, 100), 10, c(0, 5, 5, 5)))
e2 <- sr_el(pab, "x", 1L, 2L, "F2", thr = 0.02)
expect(near(e2[8], 36 / 17) && near(sr_el(pab, "x", 1L, 2L, "F1")[8], 5),
       "F2: a bank under thr takes the pooled rate of the low-bad-loan bank-quarters")
expect(near(sr_el(pab, "x", 1L, 2L, "F2", thr = 0.005)[6], 4.5), "F2: a bank over thr keeps its own rate")

# ---- no 30-89 in the window: roll 0, the bank keeps its own loss rate ---------------
# Bank F, qi 1-4: serious 10, 30-89 0, charge-offs 0, 2, 2, 2. H = 1, K = 2 at qi 4:
# r = 0 / 0 with known rows -> 0; L = 4 / 20 = 0.2; base 10; EL = 2.
expect(near(sr_el(panel(1L, 1:4, 10, 0, c(0, 2, 2, 2)), "x", 1L, 2L, "F1")[4], 2),
       "a bank with no 30-89 balance rolls nothing (r = 0), not 'no history'")

# ---- cap: an upper bound on L (L <= 1: a dollar of bad loans loses at most a dollar) --
# Bank E, qi 1-4: serious 1, 30-89 10, charge-offs 0, 20, 20, 20. H = 1, K = 2 at qi 4:
# r = 40 / 20 -> 1; L = 40 / (2 + 1 x 20) = 40 / 22; base = 11. Uncapped EL = 20, capped 11.
pe <- panel(1L, 1:4, 1, 10, c(0, 20, 20, 20))
expect(near(sr_el(pe, "x", 1L, 2L, "F1")[4], 20) && near(sr_el(pe, "x", 1L, 2L, "F1", cap = 1)[4], 11),
       "cap = 1 bounds the loss rate at a dollar per dollar of bad loans; none by default")
# On a fallback row the bound applies to the rate actually used. Bank H (qi 1-5): serious 10,
# 30-89 10, charge-offs 0, 0, 10, 10, 10. Bank G (qi 3-5): serious 1, 30-89 10, no charge-offs.
# H = 2, K = 1, G at qi 4: own roll known (qi 3: r = 0), own L not (needs qi <= 2) -> industry.
# Industry r (qi 3 rows): (10 + 0) / 20 = 0.5; L (qi 2: H's F_2 = 20) = 20 / (10 + 0.5 x 10) = 4/3;
# base 1 + 0.5 x 10 = 6; EL 8, bounded at 1 x 6 = 6 (not at G's own base 1).
pgh <- rbind(panel(1L, 1:5, 10, 10, c(0, 0, 10, 10, 10)), panel(2L, 3:5, 1, 10, 0))
expect(near(sr_el(pgh, "x", 2L, 1L, "F1")[7], 8) && near(sr_el(pgh, "x", 2L, 1L, "F1", cap = 1)[7], 6),
       "cap on a fallback row bounds the industry rate on the industry base")

# ---- nq_flags: quarter-over-quarter growth of a stock, per $ of last quarter's loans --
# Loans 1000. Bank 1: stock 10 for 9 quarters, then 30 -> g = 0.02 at qi 10, 0 before.
# Bank 2: flat -> g = 0. Bank 3: 0, 10, 0, 10, ..., 0, then 40: g = +-0.01, then 0.04.
#   own: g > mean + 2 sd (sample sd) of the bank's previous 8 g, with >= 4 of them, and g > 0.
#     bank 1 qi 10: sd 0, 0.02 > 0 -> flag. bank 3 qi 10: mean 0, sd = sqrt(8e-4 / 7),
#     0.04 > 0.0214 -> flag; qi 8: 6 earlier g, sd = sqrt(6e-4 / 5), 0.01 < 0.0219 -> none.
#   ind: g above the quarter's industry p95 (R type 7). qi 10: g = {0.02, 0, 0.04}:
#     p95 = 0.02 + 0.9 x 0.02 = 0.038 -> only bank 3. Even qi 2-8: g = {0, 0, 0.01},
#     p95 = 0.009 -> bank 3 again (rows 22, 24, 26, 28).
st <- c(rep(10, 9), 30, rep(10, 10), rep(c(0, 10), 4), 0, 40)
f <- nq_flags(st, ln = rep(1000, 30), cert = rep(1:3, each = 10), qi = rep(1:10, 3))
expect(near(f$g[c(1, 10, 30)], c(NA, 0.02, 0.04)), "g = change in the stock / last quarter's loans")
expect(identical(which(f$own), c(10L, 30L)), "own flag: above the bank's trailing mean + 2 sd, needs 4 earlier quarters")
expect(identical(which(f$ind), c(22L, 24L, 26L, 28L, 30L)),"industry flag: above the quarter's industry p95")

if (n_fail) stop(n_fail, " test(s) failed") else cat("all passed\n")
