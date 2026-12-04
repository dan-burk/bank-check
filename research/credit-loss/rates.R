# Credit-loss rates and expected loss: plain ratios of sums, no fitting.
# Pure functions on the panel from load.R (sorted by CERT, qi; one row per
# bank-quarter with no gaps). Every rate at as-of quarter T uses only
# quarters whose outcome was known at T, so the same code gives both the
# out-of-sample test and today's estimate. Formulas (docs/specs/credit-loss.md):
#
#   S = 90+ days past due + nonaccrual,  P3 = 30-89 days past due,
#   NCO = net charge-offs in a quarter,  F_H(t) = NCO(t+1) + ... + NCO(t+H)
#
#   new serious   N(t+1) = max(0, S(t+1) - S(t) + NCO(t+1))
#   roll rate     r = sum N(t+1) / sum P3(t)                 over t <= T-1
#   loss rate     L = sum F_H(t) / sum [S(t) + r * P3(t)]   over t <= T-H
#   expected loss EL(T) = L * [S(T) + r * P3(T)]
#
#   trend: rate = w * (last K quarters) + (1 - w) * (all quarters)
#   thin history: EL = z * bank's own + (1 - z) * industry by class,
#                 z = min(1, n / N_FULL), n = the bank's quarters with any
#                 past-due or nonaccrual loans and a known outcome
#   r is capped to [0, 1]. L is capped per class (CAP, Daniel Dec 2):
#     CAP = "p90" (cap B, default): the class's 90th percentile (R type 7)
#       of its yearly industry loss rates known at T (cl_ind_yearly,
#       cl_cap_oos); under CAP_MIN_YEARS known years, L_MAX instead.
#     CAP = "flat" (cap A, until Dec 2): L in [0, L_MAX]. With L_MAX = 1 a
#       dollar of problem loans never predicts more than a dollar of loss.
#     CAP = "none" (Daniel, Dec 3; grid.R): L in [0, Inf), no upper bound.
#   The cap applies to bank and industry rates alike. Thin history keeps the
#   bank's own rate (z is reported only); the industry class rate is used
#   only where the bank has no usable history for the class.

#   serious-only variant (p3 = FALSE): 30-89 is ignored, r = 0, so
#   L = sum F_H / sum S and EL = L * S. 30-89 is reported only from 2001,
#   so this is the only form that can be tested on 1984-2000.

CL_PARAMS <- list(H = 4L, K = 8L, w = 0.5, N_FULL = 20L, CAP = "p90", L_MAX = 1, p3 = TRUE)
CAP_MIN_YEARS <- 3L

# x shifted within a bank: row i gets row i+k (k < 0: an earlier quarter),
# NA past either end of the bank's rows
lead_k <- function(x, cert, k) {
  n <- length(x); j <- seq_len(n) + k
  ok <- j >= 1 & j <= n
  ok[ok] <- cert[j[ok]] == cert[seq_len(n)[ok]]
  out <- rep(NA_real_, n); out[ok] <- x[j[ok]]; out
}

# Per-row inputs for one class: today's stocks, and the training
# contributions this row makes once its outcome is known.
cl_contrib <- function(d, cls, H, use_p3 = TRUE) {
  s <- d[[paste0("s_", cls)]]; p3 <- d[[paste0("p3_", cls)]]; nco <- d[[paste0("nco_", cls)]]
  if (!use_p3) p3 <- ifelse(is.na(s), NA_real_, 0)   # serious-only variant: 30-89 ignored by design
  n1 <- pmax(0, lead_k(s, d$CERT, 1) - s + lead_k(nco, d$CERT, 1))
  f <- Reduce(`+`, lapply(seq_len(H), function(k) lead_k(nco, d$CERT, k)))
  ok_r <- !is.na(n1) & !is.na(p3)
  ok_l <- !is.na(f) & !is.na(s) & !is.na(p3)
  data.frame(s = s, p3 = p3, f = f,
             rn = ifelse(ok_r, n1, 0), rd = ifelse(ok_r, p3, 0),
             lf = ifelse(ok_l, f, 0), ls = ifelse(ok_l, s, 0), lp = ifelse(ok_l, p3, 0),
             lc = as.numeric(ok_l & (s + p3) > 0))
}

# Sum of x over the bank's rows i-lag-K+1 .. i-lag (K = Inf: all earlier rows)
win_sum <- function(x, cert, lag, K = Inf) {
  n <- length(x); G <- c(0, cumsum(x)); i <- seq_len(n)
  start <- match(cert, cert)               # first row of the bank (sorted)
  e <- i - lag
  has <- e >= start                        # the bank has rows that old
  e <- pmax(e, start - 1)                  # then the window is empty: G[e+1] - G[b] = 0
  b <- if (is.finite(K)) pmax(start, e - K + 1) else start
  ifelse(has, G[e + 1] - G[pmin(b, e + 1)], 0)
}

# The same over quarters for the industry: sum over all banks of x in
# quarters T-lag-K+1 .. T-lag, returned per row (by the row's quarter)
ind_sum <- function(x, qi, lag, K = Inf, nq = max(qi)) {
  tot <- numeric(nq); a <- tapply(x, qi, sum); tot[as.integer(names(a))] <- a
  G <- c(0, cumsum(tot)); e <- pmax(qi - lag, 0)
  b <- if (is.finite(K)) pmax(e - K, 0) else 0
  G[e + 1] - G[b + 1]
}

ratio <- function(a, b) ifelse(b > 0, a / b, NA_real_)
clamp01 <- function(x) pmin(pmax(x, 0), 1)
blend <- function(rec, long, w) ifelse(is.na(rec), long, w * rec + (1 - w) * long)

# Rates for one class from summed training inputs (sum_fn = win_sum-style
# closure taking (x, lag, K)). cap: upper bound on L, scalar or one per row.
# Returns r, L, n, EL on today's stocks.
cl_rates <- function(ct, sum_fn, p, cap = p$L_MAX) {
  S <- function(x, lag, K = Inf) sum_fn(ct[[x]], lag, K)
  r_long <- ratio(S("rn", 1), S("rd", 1))
  r_rec  <- ratio(S("rn", 1, p$K), S("rd", 1, p$K))
  r <- if (isTRUE(p$p3)) clamp01(blend(r_rec, r_long, p$w)) else rep(0, nrow(ct))
  L_long <- ratio(S("lf", p$H), S("ls", p$H) + r * S("lp", p$H))
  L_rec  <- ratio(S("lf", p$H, p$K), S("ls", p$H, p$K) + r * S("lp", p$H, p$K))
  L <- pmin(pmax(blend(L_rec, L_long, p$w), 0), cap)
  base <- ct$s + r * ct$p3
  data.frame(r = r, L = L, n = S("lc", p$H), base = base, el = L * base)
}

# Yearly industry loss rate for one class. ct = cl_contrib() output; qi,
# year, ln (class loan balance) per row. Rows used as in calibrate.R: some
# problem loans, roll inputs or charge-offs, a known outcome and a balance.
#   r_y = sum N(t+1) / sum P3(t),  L_y = sum F_H(t) / sum [S(t) + r_y x P3(t)]
#   over the quarters t of year y; known once the year's Q4 outcome is: qi(Q4) + H
cl_ind_yearly <- function(ct, qi, year, ln, H, min_rows = 100L) {
  use <- (ct$rd + ct$rn > 0 | ct$ls + ct$lp + abs(ct$lf) > 0) & !is.na(ct$f) & !is.na(ln)
  do.call(rbind, lapply(sort(unique(year[use])), function(y) {
    k <- use & year == y
    r <- clamp01(sum(ct$rn[k]) / sum(ct$rd[k]))
    L <- if (sum(k) >= min_rows) sum(ct$lf[k]) / (sum(ct$ls[k]) + r * sum(ct$lp[k])) else NA_real_
    data.frame(year = y, L = L, known_qi = max(qi[k]) + as.integer(H), rows = sum(k))
  }))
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

# The cap on L for one class, per row (CAP in CL_PARAMS)
cl_cap <- function(d, ct, cls, p) {
  if (identical(p$CAP, "flat")) return(p$L_MAX)
  if (identical(p$CAP, "none")) return(Inf)
  stopifnot(identical(p$CAP, "p90"))
  yl <- cl_ind_yearly(ct, d$qi, d$RISDATE %/% 10000, d[[paste0("ln_", cls)]], p$H)
  cl_cap_oos(yl, d$qi, fallback = p$L_MAX)
}

# Expected loss per bank-quarter under each model. Returns one data frame
# with the target (actual F_H), the stocks, and one EL column per model.
cl_models <- function(d, p = CL_PARAMS, classes = CL_CLASS) {
  bank <- function(x, lag, K) win_sum(x, d$CERT, lag, K)
  ind  <- function(x, lag, K) ind_sum(x, d$qi, lag, K)
  tot <- cl_contrib(d, "tot", p$H, isTRUE(p$p3))
  cap <- cl_cap(d, tot, "tot", p)
  b_tot <- cl_rates(tot, bank, p, cap); i_tot <- cl_rates(tot, ind, p, cap)
  out <- data.frame(CERT = d$CERT, qi = d$qi, RISDATE = d$RISDATE, ln = d$ln_tot,
                    s = tot$s, p3 = tot$p3, actual = tot$f, n_hist = b_tot$n,
                    r_bank = b_tot$r, L_bank = b_tot$L, r_ind = i_tot$r, L_ind = i_tot$L)
  out$z <- pmin(1, b_tot$n / p$N_FULL)
  # bank-own total; no usable history -> industry total
  out$bank_tot <- ifelse(is.na(b_tot$el), i_tot$el, b_tot$el)
  out$ind_tot <- i_tot$el
  ind_c <- bank_c <- blend_c <- 0
  for (c in classes) {
    ct <- cl_contrib(d, c, p$H, isTRUE(p$p3))
    cap <- cl_cap(d, ct, c, p)
    bc <- cl_rates(ct, bank, p, cap); ic <- cl_rates(ct, ind, p, cap)
    zc <- pmin(1, bc$n / p$N_FULL)
    own <- ifelse(is.na(bc$el), ic$el, bc$el)
    ind_c <- ind_c + ic$el
    bank_c <- bank_c + own
    blend_c <- blend_c + ifelse(is.na(bc$el), ic$el, zc * bc$el + (1 - zc) * ic$el)
    out[[paste0("r_ind_", c)]] <- ic$r; out[[paste0("L_ind_", c)]] <- ic$L
  }
  out$ind_cls <- ind_c; out$bank_cls <- bank_c; out$blend_cls <- blend_c
  # Daniel's structure: bank's own total, blended toward industry by class
  out$blend_tot <- ifelse(is.na(b_tot$el), ind_c, out$z * b_tot$el + (1 - out$z) * ind_c)
  out$thumb <- 0.9 * d$na_tot   # rule of thumb: 90% of nonaccrual
  out
}

CL_MODELS <- c(thumb = "Rule of thumb: 90% of nonaccrual",
               ind_tot = "Industry, all loans",
               ind_cls = "Industry by class (bank's mix)",
               bank_tot = "Bank's own, all loans",
               bank_cls = "Bank's own, by class",
               blend_tot = "Bank's own all-loans, blended to industry by class",
               blend_cls = "Bank's own by class, blended to industry by class")
