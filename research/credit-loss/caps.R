# Loss-rate cap and thin-history rule (Daniel, 2026-12-02). Pure functions,
# used by caps_study.R. Formulas (docs/specs/credit-loss.md, "Loss cap and
# thin history, Dec 2"):
#
#   yearly industry loss rate, class c, year y (all banks summed, as calibrate.R):
#     r_y = sum N(t+1) / sum P3(t),     L_y = sum F_H(t) / sum [S(t) + r_y x P3(t)]
#     over the quarters t of year y; known once the year's Q4 outcome is: qi(Q4) + H
#   cap at quarter T = 90th percentile (R's default, type 7) of the L_y known by T;
#     fewer than CAP_MIN_YEARS known -> the flat cap 1
#   thin history: n < N_FULL quarters with problem loans and a known outcome
#     -> the industry class rate instead of the bank's own

CAP_MIN_YEARS <- 3L

# Yearly industry loss rate for one class. ct = cl_contrib() output; qi,
# year, ln (class loan balance) per row. Rows used as in calibrate.R: some
# problem loans, roll inputs or charge-offs, a known outcome and a balance.
cl_ind_yearly <- function(ct, qi, year, ln, H, min_rows = 100L) {
  use <- (ct$rd + ct$rn > 0 | ct$ls + ct$lp + abs(ct$lf) > 0) & !is.na(ct$f) & !is.na(ln)
  do.call(rbind, lapply(sort(unique(year[use])), function(y) {
    k <- use & year == y
    r <- clamp01(sum(ct$rn[k]) / sum(ct$rd[k]))
    L <- if (sum(k) >= min_rows) sum(ct$lf[k]) / (sum(ct$ls[k]) + r * sum(ct$lp[k])) else NA_real_
    data.frame(year = y, L = L, known_qi = max(qi[k]) + as.integer(H), rows = sum(k))
  }))
}

# Expected loss for one class under a cap and a thin-history rule.
# own, ind: data frames with L (uncapped, from cl_rates with L_MAX = Inf) and
# base = S + r x P3; own also has n. cap: scalar or one per row (Inf = none).
# thin = "own": the bank's rate whenever it has any history (the current rule);
# thin = "industry": the industry class rate when n < n_full.
cl_el_variant <- function(own, ind, cap, thin = c("own", "industry"), n_full = 20L) {
  thin <- match.arg(thin)
  capped <- function(L) pmin(pmax(L, 0), cap)
  el_own <- capped(own$L) * own$base
  el_ind <- capped(ind$L) * ind$base
  use_ind <- is.na(el_own) | (thin == "industry" & own$n < n_full)
  ifelse(use_ind, el_ind, el_own)
}

# Out-of-sample cap for each row: p90 of the yearly rates with known_qi <= row_qi.
cl_cap_oos <- function(yearly, row_qi, prob = 0.9, min_years = CAP_MIN_YEARS, fallback = 1) {
  y <- yearly[!is.na(yearly$L), ]
  # one cap per distinct quarter, then looked up per row
  qs <- sort(unique(row_qi))
  caps <- vapply(qs, function(q) {
    v <- y$L[y$known_qi <= q]
    if (length(v) < min_years) fallback else unname(quantile(v, prob))
  }, numeric(1))
  caps[match(row_qi, qs)]
}
