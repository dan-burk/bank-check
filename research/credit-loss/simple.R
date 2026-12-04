# Daniel's simple models (Dec 3): "Why not just do roll rates?" Pure
# functions on the panel from load.R (sorted by CERT, qi; one row per
# bank-quarter, no gaps). Same notation and out-of-sample timing as rates.R:
#   roll rate  r = new serious N(t+1) / 30-89 P3(t), loss rate L = F_H(t) / [S(t) + r P3(t)]
#   EL(T) = L x [S(T) + r x P3(T)], from the bank's own last K quarters whose
#   outcome is known at T. No cap on L; r stays in [0, 1] (it is a share),
#   and is 0 when the window has known quarters but no 30-89 loans.
#   No own loss history -> the industry rate (and base) over the same K quarters.
# Fixes for a small denominator (S summed over the lookback):
#   F0: average of the quarterly ratios (each quarter's own r_t and L_t)
#   F1: ratio of sums over the lookback
#   F2: F1, but a bank whose serious loans are under thr of its loans over its
#       last K quarters takes the pooled L of all such low-bad-loan bank-quarters
#       (applied to its own base: own serious + own r x 30-89)
# S3 (nq_flags): quarter-over-quarter growth of a problem-loan stock.

# Rates from summed inputs (sum_fn(x, lag, K)); fix F0 or F1
sr_rates <- function(ct, sum_fn, H, K, fix) {
  S <- function(x, lag) sum_fn(x, lag, K)
  # ct$okr: the row's roll is known. Known rows with no 30-89 at all roll
  # nothing (r = 0); no known rows at all = no history (NA).
  if (fix == "F0") {
    # each quarter's own ratios, then their plain average over the window
    rt <- ifelse(ct$okr, ifelse(ct$rd > 0, ct$rn / ct$rd, 0), NA_real_)
    den <- ifelse(is.na(rt) & ct$lp > 0, NA_real_, ct$ls + clamp01(ifelse(is.na(rt), 0, rt)) * ct$lp)
    lt <- ifelse(!is.na(den) & den > 0, ct$lf / den, NA_real_)
    avg <- function(v, lag) ratio(S(ifelse(is.na(v), 0, v), lag), S(as.numeric(!is.na(v)), lag))
    r <- clamp01(avg(rt, 1)); L <- pmax(0, avg(lt, H))
    return(data.frame(r = r, L = L, base = ct$s + r * ct$p3))
  }
  r <- ifelse(S(as.numeric(ct$okr), 1) > 0 & S(ct$rd, 1) == 0, 0, clamp01(ratio(S(ct$rn, 1), S(ct$rd, 1))))
  L <- pmax(0, ratio(S(ct$lf, H), S(ct$ls, H) + r * S(ct$lp, H)))
  data.frame(r = r, L = L, base = ct$s + r * ct$p3)
}

# Expected loss per row of d for one class cls (columns s_, p3_, nco_, ln_)
sr_el <- function(d, cls, H, K, fix = c("F0", "F1", "F2"), thr = NA, cap = Inf) {
  fix <- match.arg(fix)
  ct <- cl_contrib(d, cls, H)
  nco <- d[[paste0("nco_", cls)]]
  ct$okr <- !is.na(ct$s) & !is.na(ct$p3) & !is.na(lead_k(ct$s, d$CERT, 1)) & !is.na(lead_k(nco, d$CERT, 1))
  bank <- function(x, lag, K) win_sum(x, d$CERT, lag, K)
  ind  <- function(x, lag, K) ind_sum(x, d$qi, lag, K)
  own <- sr_rates(ct, bank, H, K, if (fix == "F0") "F0" else "F1")
  ind_r <- sr_rates(ct, ind, H, K, "F1")
  el <- own$L * own$base
  if (fix == "F2") {
    ln <- d[[paste0("ln_", cls)]]
    ok <- !is.na(ct$s) & !is.na(ln) & ln > 0
    low <- ok & ct$s / ln < thr                       # training rows in the bucket
    cb <- ct; for (v in c("rn", "rd", "lf", "ls", "lp")) cb[[v]] <- ifelse(low, ct[[v]], 0)
    cb$okr <- low & ct$okr
    bkt <- sr_rates(cb, ind, H, K, "F1")              # pooled over all banks' low rows
    w0 <- function(x) win_sum(ifelse(ok, x, 0), d$CERT, 0, K)
    member <- ratio(w0(ct$s), w0(ln)) < thr           # the bank's last K quarters, known at T
    use <- !is.na(member) & member & !is.na(bkt$L)
    el[use] <- bkt$L[use] * own$base[use]
  }
  # cap: an upper bound on L (Inf = none, Daniel's model), on the base the EL used
  use_ind <- is.na(el)
  el <- ifelse(use_ind, ind_r$L * ind_r$base, el)
  base <- ifelse(use_ind, ind_r$base, own$base)
  ifelse(!is.na(base) & base > 0, pmin(el, cap * base), el)
}

# S3: g = (x(t) - x(t-1)) / loans(t-1). own = g above the bank's mean + z sd of
# its previous n_own g (at least min_n of them); ind = g above the quarter's
# industry p_ind quantile. Both need g > 0. All known at T.
nq_flags <- function(x, ln, cert, qi, n_own = 8L, z = 2, min_n = 4L, p_ind = 0.95) {
  g <- (x - lead_k(x, cert, -1)) / ifelse(lead_k(ln, cert, -1) > 0, lead_k(ln, cert, -1), NA)
  has <- !is.na(g); g0 <- ifelse(has, g, 0)
  n <- win_sum(as.numeric(has), cert, 1, n_own)
  s1 <- win_sum(g0, cert, 1, n_own); s2 <- win_sum(g0^2, cert, 1, n_own)
  mu <- s1 / n; sd <- sqrt(pmax(0, (s2 - n * mu^2) / (n - 1)))
  own <- has & n >= min_n & g > 0 & g > mu + z * sd
  q <- ave(g, qi, FUN = function(v) unname(quantile(v, p_ind, na.rm = TRUE)))
  ind <- has & g > 0 & g > q
  data.frame(g = g, own = own, ind = ind)
}
