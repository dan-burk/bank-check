# Checks on group_quarterly and group_run. stop()s on the first failure.

# gq: build_group_quarterly(); files, groups, hl: its inputs; newest: newest
# FDIC quarter. Every member filed in the newest quarter; one row per group
# and quarter; and, recomputed from raw, each group's newest summed fields
# and hidden loss equal the sum over its members.
check_group_quarterly <- function(gq, files, groups, hl, newest) {
  check(!anyDuplicated(gq[c("group", "RISDATE")]), "group_quarterly: repeated group and quarter")
  x <- as.data.frame(read_parquet(files[raw_rds(files) == newest],
                                  col_select = c("CERT", AGG_FIELDS)))
  for (gname in unique(groups$group)) {
    certs <- groups$CERT[groups$group == gname]
    miss <- setdiff(certs, x$CERT)
    check(!length(miss), paste0("group ", gname, ": members that did not file in ", newest, ": ",
                                paste(miss, collapse = ",")))
    q <- gq[gq$group == gname & gq$RISDATE == newest, ]
    check(nrow(q) == 1 && q$n_banks == length(certs), paste0("group ", gname, ": no row or a member short in ", newest))
    m <- x[x$CERT %in% certs, ]
    for (v in AGG_FIELDS[!is.na(unlist(q[AGG_FIELDS]))]) {
      check(abs(q[[v]] - sum(as.numeric(m[[v]]), na.rm = TRUE)) < 0.5,
            paste0("group ", gname, " ", v, " is not the sum of its members"))
    }
    h <- hl[hl$CERT %in% certs & hl$RISDATE == newest & !is.na(hl$hidden_loss), ]
    check(isTRUE(q$hl_n == nrow(h)) && isTRUE(abs(q$hidden_loss - sum(h$hidden_loss)) < 0.5),
          paste0("group ", gname, " hidden_loss is not the sum of its members"))
  }
}

# gr: build_group_run()$mart; rs: tonight's run_stress mart. At haircut 0
# the group run is run_stress on the members: in each run, n_simulated =
# members with a result, n_broken at s = members whose run_stress breaking
# point is at most s, first_bp = the smallest. Plus: one cell per run x
# haircut x s, counts and dollars in range.
check_group_run <- function(gr, rs, groups, newest, params = GR_PARAMS) {
  check(all(gr$RISDATE == newest), paste("group_run is not for the newest quarter", newest))
  n_cells <- length(RS_CONFIGS) * length(params$haircuts) * length(params$s_grid)
  for (gname in unique(groups$group)) {
    g <- gr[gr$group == gname, ]
    certs <- groups$CERT[groups$group == gname]
    check(nrow(g) == n_cells && !anyDuplicated(g[c("run", "haircut", "s")]),
          paste0("group_run ", gname, ": not one cell per run x haircut x run size"))
    check(all(g$n_broken <= g$n_simulated & g$n_simulated <= g$n_members),
          paste0("group_run ", gname, ": more broken than simulated, or simulated than members"))
    check(all(g$fdic_cost >= 0 & g$rh_stuck <= params$sweep + 1e-6),
          paste0("group_run ", gname, ": negative cost or more than the whole sweep stuck"))
    miss <- setdiff(certs, rs$CERT)   # run_stress has every filer
    check(!length(miss), paste0("group ", gname, ": members that did not file in ", newest, ": ",
                                paste(miss, collapse = ",")))
    r <- rs[rs$CERT %in% certs, ]
    for (k in names(RS_CONFIGS)) {
      bp <- r[[paste0("bp_", k)]]
      c0 <- g[g$run == k & g$haircut == 0, ]
      want <- vapply(c0$s, function(s) sum(!is.na(bp) & bp <= s + 1e-9), 1L)
      first <- if (all(is.na(bp))) NA_real_ else min(bp, na.rm = TRUE)
      check(identical(as.integer(c0$n_broken), as.integer(want)) &&
              all(c0$n_simulated == sum(!is.na(r[[paste0("how_", k)]]))) &&
              identical(is.na(c0$first_bp), rep(is.na(first), nrow(c0))) &&
              all(is.na(first) | abs(c0$first_bp - first) < 1e-9),
            paste0("group_run ", gname, " ", k, " at haircut 0 disagrees with run_stress"))
    }
  }
}
