# Marts: group_quarterly and group_run, for the bank groups listed in
# pipeline/static/groups.csv (one today: Robinhood's cash sweep banks).
# Membership is today's list applied to every quarter, so the history is
# "today's members, looked back", not the program as it was then.
#
#   group_quarterly  (group, quarter): industry_quarterly's columns summed
#                    over the members that filed (group_totals()), plus
#                    n_members (on the list) and, from hidden_loss_history,
#                    the hidden-loss pieces summed over members with an
#                    estimate: hl_n, hl_ASSET, hl_EQTOT, loss_htm, loss_afs,
#                    loss_loans_res, loss_loans_oth, hidden_loss (NA before
#                    1997 Q2 or when no member has an estimate)
#   group_run        (group, run, haircut, run size s), newest quarter: the
#                    cells of group_run() (R/groups.R), plus RISDATE,
#                    n_members, first_name, cost_rate, cost_rate_n,
#                    sweep_asof (date of Robinhood's sweep figures; the
#                    rh_* columns are Robinhood's, so a second group needs
#                    its own figures), method_version

GROUPS_PATH <- file.path("pipeline", "static", "groups.csv")

read_groups <- function(path = GROUPS_PATH) {
  g <- utils::read.csv(path, colClasses = c(CERT = "integer"), na.strings = "")
  need <- c("group", "CERT", "name", "source_url", "as_of", "note")
  if (!all(need %in% names(g))) stop("groups.csv lacks: ", paste(setdiff(need, names(g)), collapse = ","))
  if (anyNA(g$CERT) || anyDuplicated(g[c("group", "CERT")])) stop("groups.csv: missing or repeated CERT")
  g
}

# files: raw quarters; groups: read_groups(); hl: hidden_loss_history rows
# (only CERT, RISDATE, ASSET, EQTOT and GROUP_HL_SUMS are read)
build_group_quarterly <- function(files, groups, hl) {
  cols <- c("CERT", "RISDATE", AGG_FIELDS)
  out <- list()
  for (gname in unique(groups$group)) {
    certs <- groups$CERT[groups$group == gname]
    rows <- lapply(files, function(f) {
      group_totals(as.data.frame(read_parquet(f, col_select = cols)), certs)
    })
    g <- do.call(rbind, rows)
    g$RISDATE <- as.integer(g$RISDATE)
    g <- merge(g, group_hidden(hl, certs), by = "RISDATE", all.x = TRUE)
    out[[gname]] <- data.frame(group = gname, n_members = length(certs), g)
  }
  out <- do.call(rbind, out)
  out <- out[order(out$group, -out$RISDATE), ]
  rownames(out) <- NULL
  out
}

# f: the newest raw quarter; hl: the hidden_loss mart; fails: raw failures
# list. Returns list(mart, banks): banks is group_run()'s per-member table.
build_group_run <- function(f, hl, groups, fails, params = GR_PARAMS) {
  cur <- as.data.frame(read_parquet(f, col_select = RS_FIELDS))
  rd <- as.integer(cur$RISDATE[1])
  hlq <- hl[hl$RISDATE == rd, ]
  cr <- big_bank_cost_rate(fails, params$cost_min_asset)
  out <- list(); banks <- list()
  for (gname in unique(groups$group)) {
    gm <- groups[groups$group == gname, ]
    d <- rs_inputs(cur[as.integer(cur$CERT) %in% gm$CERT, ], hlq)
    p <- utils::modifyList(params, list(cost_rate = cr$rate, n_program = nrow(gm)))
    r <- group_run(d, p)
    out[[gname]] <- data.frame(
      group = gname, RISDATE = rd, n_members = nrow(gm), r$cells,
      first_name = gm$name[match(r$cells$first_cert, gm$CERT)],
      cost_rate = cr$rate, cost_rate_n = cr$n, sweep_asof = params$sweep_asof,
      method_version = params$method_version)
    banks[[gname]] <- data.frame(group = gname, r$banks)
  }
  mart <- do.call(rbind, out); banks <- do.call(rbind, banks)
  rownames(mart) <- rownames(banks) <- NULL
  list(mart = mart, banks = banks, cost = cr)
}

# The headline: per group, members, hidden loss vs equity, and per haircut
# the first break and the worst cell
report_groups <- function(gq, gr, cost) {
  cat(sprintf("group cost rate: FAILUREs over $%.0fB: %d banks (%s), $%.1fB / $%.1fB = %.2f%%; %d without a COST\n",
              cost$min_asset / 1e6, cost$n, paste(cost$banks, collapse = ", "),
              cost$cost / 1e6, cost$assets / 1e6, 100 * cost$rate, cost$n_no_cost))
  for (gname in unique(gq$group)) {
    q <- gq[gq$group == gname, ][1, ]
    cat(sprintf("group %s %d: %d of %d members filed, assets $%.0fB, equity $%.0fB; hidden loss $%.0fB (%d members) = %.0f%% of their equity\n",
                gname, q$RISDATE, q$n_banks, q$n_members, q$ASSET / 1e6, q$EQTOT / 1e6,
                q$hidden_loss / 1e6, q$hl_n, 100 * q$hidden_loss / q$hl_EQTOT))
    g <- gr[gr$group == gname, ]
    for (h in unique(g$haircut)) for (k in unique(g$run)) {
      c1 <- g[g$haircut == h & g$run == k & g$s == 1, ]
      cat(sprintf("  haircut %2.0f%% %-10s first break %s; at 100%%: %d of %d broken, FDIC $%.1fB, Robinhood $%.1fB stuck\n",
                  100 * h, k, if (is.na(c1$first_bp)) "none" else
                    sprintf("%.1f%% (%s)", 100 * c1$first_bp, c1$first_name),
                  c1$n_broken, c1$n_simulated, c1$fdic_cost / 1e6, c1$rh_stuck / 1e6))
    }
  }
}
