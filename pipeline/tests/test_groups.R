# R/groups.R, marts/groups.R and checks/groups.R: bank groups (Robinhood's
# cash sweep banks) summed like the industry, and the group run test.
# Hand-built banks with hand-computed answers, plus the run_stress fixture.
near <- function(a, b, tol = 1e-9) {
  length(a) == length(b) && identical(is.na(a), is.na(b)) &&
    all(abs(a - b)[!is.na(b)] <= tol)
}

# ---- Securities haircut in run_sim -----------------------------------------
# Bank A of test_run_stress.R: cash 60 (40 above the floor), fed funds 10,
# AFS fair value 200 (cost 220). With a 10% fire-sale discount AFS sells
# for 180: a 50% uninsured run (200) takes 40 + 10 + 150 of AFS. Each $1
# raised costs (220 - 180) / 180 = 2/9 of Tier 1 and writes off 20 / 180 =
# 1/9 of book value: loss 33.33, assets 1000 - 200 - 16.67 = 783.33.
A <- data.frame(CERT = 1L, ASSET = 1000, RBCT1J = 80, DEP = 900, DEPDOM = 900,
                DEPUNINS = 400, CHBAL = 60, FREPO = 10, TRADE = 0, SCAA = 220,
                SCAF = 200, SCHA = 300, SCHF = 250, LNLSNET = 300, LNLSGR = 300,
                OTHBFHLB = 0, loan_disc = 0.1)
p10 <- utils::modifyList(RS_PARAMS, list(sec_haircut = 0.10))
r <- run_sim(A, 0.5, "unins", params = p10)
expect(near(c(r$from_afs, r$loss, r$asset_after), c(150, 150 * 2 / 9, 1000 - 200 - 150 / 9)),
       "securities haircut: AFS sells at 90% of fair value, the gap is lost and written off")
# HTM: fair value 250 sells for 225, book 300. A run of 455 = 40 + 10 +
# AFS 180 (loss 40) + HTM 225 (loss 75), no loans: loss 115, write-offs
# 20 + 75, assets 1000 - 455 - 95 = 450
r <- run_sim(A, 455 / 900, "all", params = p10)
expect(near(c(r$from_htm, r$from_loans, r$loss, r$asset_after), c(225, 0, 115, 450), 1e-6),
       "securities haircut: HTM sells at 90% of fair value, loss 300 - 225")
expect(identical(run_sim(A, 0.7, "all"), run_sim(A, 0.7, "all", params = utils::modifyList(RS_PARAMS, list(sec_haircut = 0)))),
       "sec_haircut 0 is the default: run_stress is unchanged")

# ---- Group totals: members summed like the industry ------------------------
agg <- strsplit(STATEMENT_FIELDS, ",")[[1]]
xb <- function(CERT, v) {
  d <- as.data.frame(as.list(stats::setNames(rep(v, length(agg)), agg)))
  d$CERT <- CERT; d$RISDATE <- "20260930"; d
}
xs <- rbind(xb(1L, 10), xb(2L, 30), xb(3L, 1000))   # 3 is not a member
g <- group_totals(xs, c(1L, 2L, 9L))                 # 9 did not file
expect(g$ASSET == 40 && g$NETINCQ == 40 && g$n_banks == 2,
       "group row: member dollars summed, non-members left out, n_banks = members that filed")
xs$SCAA[2] <- NA
expect(is.na(group_totals(xs, 1:2)$SCAA) && group_totals(xs, 1:2)$ASSET == 40,
       "a field a member holding 75% of the group's assets did not report is NA, not a partial sum")
expect(is.null(group_totals(xs, 7:8)), "no member filed: no row")

# Hidden loss summed over members with an estimate, with their equity and
# assets, so (EQTOT - hidden_loss) / ASSET is on the same banks
hl <- data.frame(CERT = c(1L, 2L, 3L, 1L), RISDATE = c(20260930L, 20260930L, 20260930L, 20260630L),
                 ASSET = c(100, 50, 7, 90), EQTOT = c(10, 5, 1, 9),
                 loss_htm = c(2, NA, 1, 1), loss_afs = c(1, NA, 1, 1),
                 loss_loans_res = c(3, NA, 1, 1), loss_loans_oth = c(1, NA, 1, 1),
                 hidden_loss = c(6, NA, 3, 3))
gh <- group_hidden(hl, c(1L, 2L))
q3 <- gh[gh$RISDATE == 20260930L, ]
expect(nrow(gh) == 2 && q3$hl_n == 1 && q3$hl_ASSET == 100 && q3$hl_EQTOT == 10 &&
         q3$hidden_loss == 6 && q3$loss_htm == 2,
       "group hidden loss: members with an estimate only (2 has none), counted in hl_n")

# ---- FDIC cost rate of big failures ----------------------------------------
fl <- data.frame(NAME = c("A", "B", "C", "D", "E"),
                 RESTYPE = c("FAILURE", "FAILURE", "FAILURE", "ASSISTANCE", "FAILURE"),
                 QBFASSET = c(100, 200, 300, 400, 20), COST = c(10, 0, NA, 50, 5))
cr <- big_bank_cost_rate(fl, 50)
expect(near(cr$rate, 10 / 300) && cr$n == 2 && cr$n_no_cost == 1 && identical(cr$banks, c("A", "B")),
       "cost rate: summed COST / summed QBFASSET of FAILUREs over the size; no-COST rows counted, assistance out")

# ---- Group run: hand-built ------------------------------------------------------
# A breaks in the all-deposit run at 57.0% (test_run_stress.R): Tier 1 then
# 10 - 13/9, assets 450 - 130/9, so no hole and the FDIC cost is assets
# after x the cost rate. Robinhood: 1 of 15 members.
gp <- utils::modifyList(GR_PARAMS, list(cost_rate = 0.04, n_program = 15))
# Simulator inputs as the mart builds them (loan discount 30 / 300 = 10%)
inp <- function(x) rs_inputs(transform(x, RISDATE = 20191231L, loan_disc = NULL),
                             data.frame(CERT = x$CERT, loss_loans_res = 20, loss_loans_oth = 10))
gr <- group_run(inp(A), gp)
c0 <- gr$cells[gr$cells$run == "all" & gr$cells$haircut == 0, ]
expect(identical(c0$n_broken[c0$s %in% c(0.55, 0.6, 1)], c(0L, 1L, 1L)) &&
         all(c0$first_bp == 0.57) && all(c0$first_cert == 1L) && identical(unique(c0$first_how), "below 2%"),
       "cells: A counts as broken from its 57% breaking point on; first break 57%, below 2% (spec trap 15: how is kept)")
at1 <- c0[c0$s == 1, ]
expect(near(at1$fdic_cost, 0.04 * (450 - 130 / 9), 1e-6) && at1$broken_assets == 1000 &&
         near(at1$rh_stuck, GR_PARAMS$sweep / 15) && near(at1$rh_spread_q, GR_PARAMS$spread_q / 15),
       "cost at the breaking point: no hole, so assets after x 4%; Robinhood's even share of 1/15")
u0 <- gr$cells[gr$cells$run == "unins" & gr$cells$haircut == 0, ]
expect(all(u0$n_broken == 0L) && all(is.na(u0$first_bp)) && all(u0$fdic_cost == 0),
       "A never breaks in the uninsured run: no break, no cost, first_bp NA")
expect(nrow(gr$cells) == length(RS_CONFIGS) * length(GR_PARAMS$haircuts) * length(GR_PARAMS$s_grid),
       "one cell per run x haircut x run size")
hc <- gr$banks[gr$banks$run == "all", ]
expect(all(diff(hc$bp[order(hc$haircut)]) <= 0), "a bigger fire-sale discount never breaks A later")
# A hole: a bank already at Tier 1 -50 breaks at a 0% run, assets 1000.
# Hole 50 beats 4% x 1000 = 40.
H <- A; H$RBCT1J <- -50
hb <- group_run(inp(H), gp)$banks
hb <- hb[hb$run == "unins" & hb$haircut == 0, ]
expect(hb$bp == 0 && near(hb$fdic_cost, 50),
       "cost = the larger of the capital hole (50) and assets after x the cost rate (40)")

# ---- Group run: golden, SVB and Republic First 2022Q4 as a 'group' ---------------
fx <- readRDS(file.path("pipeline", "tests", "fixtures", "run_stress_banks.rds"))
rs22 <- run_stress(fx$q2022$cur, fx$q2022$hl)
g22 <- group_run(rs_inputs(fx$q2022$cur, fx$q2022$hl), gp)$banks
for (k in names(RS_CONFIGS)) {
  b <- g22[g22$run == k & g22$haircut == 0, ]
  expect(near(b$bp[match(rs22$CERT, b$CERT)], rs22[[paste0("bp_", k)]]),
         paste0("golden: at haircut 0 each member's ", k, " breaking point equals run_stress"))
}

# ---- The committed list ----------------------------------------------------------
grp <- read_groups()
rh <- grp[grp$group == "robinhood", ]
expect(nrow(rh) == 15 && !anyDuplicated(rh$CERT) && !983L %in% rh$CERT && 6672L %in% rh$CERT,
       "groups.csv: Robinhood's 15 program banks, Fifth Third standing in for Comerica (983)")

# ---- Builders and checks, on temp raw files --------------------------------------
suppressPackageStartupMessages(library(nanoparquet))
dir <- file.path(tempdir(), "grp_raw"); dir.create(dir, showWarnings = FALSE)
fields <- union(agg, RS_FIELDS)
qrow <- function(CERT, rd, v) {
  d <- as.data.frame(as.list(stats::setNames(rep(v, length(fields)), fields)))
  d$CERT <- CERT; d$RISDATE <- rd; d
}
# Banks 1 and 2 are the group; 3 is not. Bank 2 files only in the newest quarter.
for (rd in c("20260630", "20260930")) {
  x <- do.call(rbind, lapply(c(1L, if (rd == "20260930") 2L, 3L), function(ct) {
    r <- qrow(ct, rd, ct * 10)
    utils::modifyList(r, A[intersect(names(A), setdiff(RS_FIELDS, c("CERT", "RISDATE")))])
  }))
  nanoparquet::write_parquet(x, file.path(dir, paste0("risdate.", rd, ".parquet")))
}
files <- sort(list.files(dir, full.names = TRUE))
tg <- data.frame(group = "test", CERT = 1:2, name = c("One", "Two"))
hlh <- data.frame(CERT = c(1L, 2L, 1L), RISDATE = c(20260930L, 20260930L, 20260630L),
                  ASSET = 1000, EQTOT = 100, loss_htm = 1, loss_afs = 1, loss_loans_res = 20,
                  loss_loans_oth = 10, hidden_loss = 31)
gq <- build_group_quarterly(files, tg, hlh)
q3 <- gq[gq$RISDATE == 20260930L, ]
expect(nrow(gq) == 2 && q3$group == "test" && q3$n_banks == 2 && q3$n_members == 2 &&
         q3$ASSET == 2000 && q3$hidden_loss == 62 && gq$n_banks[gq$RISDATE == 20260630L] == 1,
       "group_quarterly: one row per group and quarter, members that filed summed, hidden loss joined")
expect(is.null(check_group_quarterly(gq, files, tg, hlh, 20260930L)), "group_quarterly checks pass")
bad <- gq; bad$ASSET[bad$RISDATE == 20260930L] <- 1999
expect_error(check_group_quarterly(bad, files, tg, hlh, 20260930L), "sum of its members",
             "check: a group total off the members' sum fails")
expect_error(check_group_quarterly(gq, files, rbind(tg, data.frame(group = "test", CERT = 5L, name = "Five")),
                                   hlh, 20260930L), "did not file",
             "check: a member missing from the newest quarter fails")

fl2 <- data.frame(NAME = "Big", RESTYPE = "FAILURE", QBFASSET = 6e7, COST = 3e6)
hla <- data.frame(CERT = 1:3, RISDATE = 20260930L, loss_loans_res = 20, loss_loans_oth = 10)
rsm <- build_run_stress(files[2], hla)$mart
gr <- build_group_run(files[2], hla, tg, fl2)
expect(all(gr$mart$group == "test") && all(gr$mart$cost_rate == 0.05) && all(gr$mart$n_members == 2) &&
         all(gr$mart$RISDATE == 20260930L),
       "group_run: cost rate from the failures list (3 / 60), members from the list")
expect(is.null(check_group_run(gr$mart, rsm, tg, 20260930L)), "group_run checks pass")
bad <- gr$mart; bad$n_broken[bad$haircut == 0 & bad$run == "all" & bad$s == 1] <- 0L
expect_error(check_group_run(bad, rsm, tg, 20260930L), "run_stress",
             "check: haircut-0 cells that disagree with run_stress fail")
expect_error(check_group_run(gr$mart, rsm[rsm$CERT != 2L, ], tg, 20260930L), "did not file",
             "check: a member missing from the newest quarter fails group_run too")
expect(identical(unique(gr$mart$sweep_asof), "2026-09-30"), "group_run: Robinhood's figures carry their date")
unlink(dir, recursive = TRUE)
