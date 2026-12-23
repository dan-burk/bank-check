# Bank groups: a fixed list of banks (pipeline/static/groups.csv) summed
# into one "bank", like the industry, and run through the deposit-run
# simulator together. One group today: Robinhood's cash sweep program
# banks. Pure: data frames in, data frames out. Dollar fields are $ thousands.
# Method and results: docs/specs/research-pipeline.md, "Robinhood sweep group".

# One quarter's members summed into one row with the app's industry_totals()
# (app/R/statements.R), so a group row has the industry row's fields and
# rules: a field the members holding COVERAGE_MIN of the group's assets did
# not all report is NA, never a partial sum. n_banks = members that filed.
# NULL when no member filed.
group_totals <- function(xs, certs) {
  m <- xs[as.integer(xs$CERT) %in% certs, , drop = FALSE]
  if (!nrow(m)) return(NULL)
  industry_totals(m)
}

# The hidden-loss pieces summed per quarter over the members that have an
# estimate (hidden_loss not NA), with those members' ASSET and EQTOT, so
# (hl_EQTOT - hidden_loss) / hl_ASSET is on the same banks. hl_n = members
# with an estimate. hl: hidden_loss_history rows (any quarters).
GROUP_HL_SUMS <- c("loss_htm", "loss_afs", "loss_loans_res", "loss_loans_oth", "hidden_loss")
group_hidden <- function(hl, certs) {
  h <- hl[hl$CERT %in% certs & !is.na(hl$hidden_loss), ]
  out <- lapply(split(h, h$RISDATE), function(q) {
    data.frame(RISDATE = as.integer(q$RISDATE[1]), hl_n = nrow(q),
               hl_ASSET = sum(q$ASSET), hl_EQTOT = sum(q$EQTOT),
               as.list(colSums(q[GROUP_HL_SUMS])))
  })
  out <- do.call(rbind, out)
  rownames(out) <- NULL
  out
}

# What failing big banks have cost the FDIC: summed COST / summed QBFASSET
# over RESTYPE "FAILURE" rows with QBFASSET above min_asset ($ thousands)
# and a COST on the list (raw failures.parquet). Rows without a COST are
# left out and counted (n_no_cost), never read as 0.
big_bank_cost_rate <- function(fails, min_asset) {
  big <- fails[fails$RESTYPE == "FAILURE" & !is.na(fails$QBFASSET) &
                 fails$QBFASSET > min_asset, ]
  has <- !is.na(big$COST)
  b <- big[has, ]
  list(min_asset = min_asset, rate = sum(b$COST) / sum(b$QBFASSET), n = nrow(b), n_no_cost = sum(!has),
       banks = b$NAME, cost = sum(b$COST), assets = sum(b$QBFASSET))
}

# The group run test's assumptions. The haircuts are labeled scenarios, not
# estimates: the extra discount on loan and securities sales (fire_haircut
# and sec_haircut in RS_PARAMS). cost_rate and n_program come from the data
# at build time (big_bank_cost_rate(), groups.csv). Robinhood's figures are
# from its Q3 2026 10-Q, $ thousands: Cash Sweep balance at 2026-09-30 and
# Cash Sweep net interest revenue in Q3 2026. It does not publish the
# split by bank, so a broken member holds an even 1 / n_program of it.
GR_PARAMS <- list(
  haircuts       = c(0, 0.05, 0.10, 0.20),
  s_grid         = round(seq(0, 1, by = 0.05), 2),
  cost_min_asset = 50e6,      # big failures for the cost rate: over $50B
  cost_rate      = NA_real_,
  n_program      = NA_integer_,
  sweep          = 32.3e6,    # $32.3B
  spread_q       = 45e3,      # $45M a quarter
  sweep_asof     = "2026-09-30",   # update both with each Robinhood 10-Q / 10-K
  method_version = "gr-1"
)

# The run test on a group's members. d: rs_inputs() rows of the members
# (one quarter). For each haircut and run (RS_CONFIGS):
#   banks  one row per member: simulated (inputs complete for the run), bp
#          and how from breaking_point() on the 0.5% grid (so at haircut 0
#          they equal run_stress), and fdic_cost, the FDIC's cost if it
#          closes the bank at its breaking point:
#            max(hole, asset_after x cost_rate), hole = max(0, -t1_after)
#   cells  one row per run size s in s_grid: members broken at or before s
#          (bp <= s: a closed bank stays closed), their assets before the
#          run, the summed fdic_cost, Robinhood's sweep at broken members
#          (sweep x n_broken / n_program) and the spread it loses each
#          quarter (spread_q x the same share), and the first member to
#          break with its breaking point and how ("below 2%" or "can't
#          pay", spec trap 15; NA if none breaks)
group_run <- function(d, params = GR_PARAMS, rs_params = RS_PARAMS) {
  banks <- list()
  for (h in params$haircuts) {
    p <- utils::modifyList(rs_params, list(fire_haircut = h, sec_haircut = h))
    for (k in names(RS_CONFIGS)) {
      cf <- RS_CONFIGS[[k]]
      ok <- d$ok_core & (cf$base != "unins" | d$ok_unins) & (!cf$fhlb | d$ok_fhlb)
      bp <- rep(NA_real_, nrow(d)); how <- rep(NA_character_, nrow(d))
      cost <- rep(NA_real_, nrow(d))
      if (any(ok)) {
        b <- breaking_point(d[ok, ], cf$base, cf$fhlb, p)
        bp[ok] <- round(b$bp, 3); how[ok] <- b$how   # on the grid, as in run_stress
        for (i in which(ok & !is.na(bp))) {
          r <- run_sim(d[i, ], bp[i], cf$base, cf$fhlb, p)
          cost[i] <- max(0, -r$t1_after, r$asset_after * params$cost_rate)
        }
      }
      banks[[length(banks) + 1]] <- data.frame(
        run = k, haircut = h, CERT = d$CERT, ASSET = d$ASSET, simulated = ok,
        bp = bp, how = how, fdic_cost = cost)
    }
  }
  banks <- do.call(rbind, banks)

  cells <- list()
  for (g in split(banks, list(banks$haircut, banks$run), drop = TRUE)) {
    first <- if (all(is.na(g$bp))) NA_integer_ else which.min(g$bp)
    for (s in params$s_grid) {
      brk <- !is.na(g$bp) & g$bp <= s + 1e-9
      n <- sum(brk)
      cells[[length(cells) + 1]] <- data.frame(
        run = g$run[1], haircut = g$haircut[1], s = s,
        n_simulated = sum(g$simulated), n_broken = n,
        broken_assets = sum(g$ASSET[brk]), fdic_cost = sum(g$fdic_cost[brk]),
        rh_stuck = params$sweep * n / params$n_program,
        rh_spread_q = params$spread_q * n / params$n_program,
        first_bp = g$bp[first], first_cert = as.integer(g$CERT[first]),
        first_how = g$how[first])
    }
  }
  cells <- do.call(rbind, cells)
  cells <- cells[order(match(cells$run, names(RS_CONFIGS)), cells$haircut, cells$s), ]
  rownames(cells) <- rownames(banks) <- NULL
  list(banks = banks, cells = cells)
}
