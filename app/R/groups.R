# Bank groups: a fixed set of banks shown as one "bank" (today Robinhood's
# cash sweep banks), from the pipeline's group_quarterly and group_run marts
# (pipeline/R/groups.R; method in docs/specs/research-pipeline.md,
# "Robinhood sweep group"). Both are optional: without group_quarterly the
# group is not in the picker; without group_run its run chart is hidden.
#
# A group is picked like a bank, under the key "grp:<group>", and gets a
# bank-like history: the summed fields as they are, and each fields_meta
# ratio as summed numerator / summed denominator, by the industry_metric()
# that draws the "All banks" lines. A ratio with no summed form (Tier 1
# leverage, NIM, employees) is NA, never 0.

GROUP_LABELS <- c(robinhood = "Robinhood banks")
GROUP_NOTES  <- c(robinhood = "Robinhood banks: Robinhood's 15 cash sweep banks combined")

group_key <- function(g) paste0("grp:", g)
is_group_key <- function(x) isTRUE(startsWith(as.character(x), "grp:"))
group_of <- function(key) sub("^grp:", "", key)

# list(q = group_quarterly, run = group_run), each NULL if missing
load_groups <- function() {
  list(q = read_mart_optional("group_quarterly"), run = read_mart_optional("group_run"))
}

# Picker entries (label -> key) for the groups the mart has, in GROUP_LABELS order
group_choices <- function(gq) {
  if (is.null(gq)) return(character(0))
  g <- intersect(names(GROUP_LABELS), unique(gq$group))
  stats::setNames(group_key(g), GROUP_LABELS[g])
}

# One group's history, oldest first, shaped like a fetched bank's
group_history <- function(gq, g, meta) {
  d <- gq[gq$group == g, ]
  d <- d[order(d$RISDATE), ]
  for (f in setdiff(strsplit(STATEMENT_FIELDS, ",")[[1]], names(d))) d[[f]] <- NA_real_
  for (code in setdiff(meta$code, names(d))) {
    s <- industry_metric(code, meta, d)
    d[[code]] <- if (is.null(s) || !meta$units[meta$code == code] %in% c("pct", "x")) NA_real_ else s$y
  }
  d$RISDATE <- as.character(d$RISDATE)
  d$NAMEFULL <- d$label <- unname(GROUP_LABELS[g])
  derive(d)
}

# The stress card's hidden-loss rows for a group, oldest first, in the
# shape hl_bank() returns: summed over the members with an estimate (hl_n
# of n_banks), equity and assets of those same members. The newest n
# quarters with an estimate (the hidden_loss mart's window).
group_hl <- function(gq, g, n = 20L) {
  d <- gq[gq$group == g & !is.na(gq$hidden_loss), ]
  d <- utils::tail(d[order(d$RISDATE), ], n)
  data.frame(RISDATE = as.integer(d$RISDATE), hidden_loss = d$hidden_loss,
             adj_equity_to_assets = (d$hl_EQTOT - d$hidden_loss) / d$hl_ASSET,
             eq_to_assets = d$hl_EQTOT / d$hl_ASSET,
             loss_to_equity = ifelse(d$hl_EQTOT > 0, d$hidden_loss / d$hl_EQTOT, NA_real_),
             pct_worst = NA_real_, na_reason = NA_character_,
             hl_n = d$hl_n, n_banks = d$n_banks)
}

# The run the card shows (chart and boxes): all deposits, no borrowing, the
# hardest of the four (most deposits out, nothing borrowed). Its worst cell
# is the group's worst in the 2026 Q3 mart.
GROUP_RUN <- "all"

# The cell with the largest FDIC cost in the card's run (zero rows if none)
group_worst <- function(gr, g) {
  d <- gr[gr$group == g & gr$run == GROUP_RUN & !is.na(gr$fdic_cost), ]
  d[which.max(d$fdic_cost), ]
}

# Heading, the chart (plot: a plotlyOutput, or NULL), and the worst cell:
# FDIC cost, Robinhood's sweep at failed members and its lost spread
group_run_ui <- function(gr, g, xs_rd, plot = NULL) {
  if (is.null(gr)) return(NULL)
  w <- group_worst(gr, g)
  if (nrow(w) == 0) return(NULL)
  where <- paste0(w$n_broken, " of ", w$n_simulated, " failed, ",
                  pct_txt(w$haircut), " discount, ", pct_txt(w$s), " out")
  htmltools::div(
    htmltools::tags$h6(if (w$RISDATE == xs_rd) "Deposit run: all leave" else
      paste0("Deposit run: all leave, ", stress_asof(w$RISDATE, xs_rd))),
    plot,
    bslib::layout_columns(
      col_widths = bslib::breakpoints(xs = 12, md = 4), gap = "0.6rem",
      stress_box("FDIC cost", fmt_value(w$fdic_cost, "usd_k"), where),
      stress_box("Robinhood cash stuck", fmt_value(w$rh_stuck, "usd_k")),
      stress_box("Robinhood spread lost", fmt_value(w$rh_spread_q, "usd_k"), "per quarter")))
}
