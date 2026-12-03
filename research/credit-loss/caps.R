# Cap and thin-history variants compared by caps_study.R (Daniel,
# 2026-12-02; docs/specs/credit-loss.md, "Loss cap and thin history, Dec 2").
# Cap B itself (cl_ind_yearly, cl_cap_oos) is in rates.R, as the default.
#   thin history: n < N_FULL quarters with problem loans and a known outcome
#     -> the industry class rate instead of the bank's own (thin = "industry")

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
