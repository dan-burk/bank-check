# Charts for the credit-loss study. Reads the CSVs that calibrate.R, oos.R
# and score.R write to out/. Run from the repo root:
#   Rscript research/credit-loss/chart.R
# Writes the PNGs here.

suppressPackageStartupMessages(library(ggplot2))
source("research/credit-loss/load.R")   # CL_CLASS_LABEL
source("research/credit-loss/rates.R")  # CL_PARAMS: the default settings
is_default <- function(x) with(CL_PARAMS, x$H == H & x$w == w & x$CAP == CAP)
DIR <- "research/credit-loss"
rd <- function(f) read.csv(file.path(DIR, "out", f))
# Categorical slots in fixed order (dataviz reference palette, light mode)
SLOT <- c("#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300", "#6250d6", "#e34948")
INK <- "#3d3d3a"; GRID <- "#e6e5e0"
theme_cl <- theme_minimal(base_size = 11) +
  theme(panel.grid.minor = element_blank(), panel.grid.major = element_line(colour = GRID, linewidth = 0.3),
        plot.title = element_text(face = "bold", colour = INK), plot.subtitle = element_text(colour = "#6b6a64"),
        axis.text = element_text(colour = "#6b6a64"), strip.text = element_text(face = "bold", colour = INK, hjust = 0),
        legend.position = "top", legend.justification = "left", plot.title.position = "plot")
stress <- data.frame(x0 = c(1989, 2007), x1 = c(1991.99, 2010.99))
band <- geom_rect(data = stress, aes(xmin = x0, xmax = x1, ymin = -Inf, ymax = Inf), inherit.aes = FALSE,
                  fill = "#f1f0ec")
band01 <- geom_rect(data = stress[2, ], aes(xmin = x0, xmax = x1, ymin = -Inf, ymax = Inf), inherit.aes = FALSE,
                    fill = "#f1f0ec")   # charts that start in 2001: 2007-10 only
save <- function(p, f, w = 10, h = 6.5) ggsave(file.path(DIR, f), p, width = w, height = h, dpi = 150, bg = "white")
cls_lab <- function(x) factor(CL_CLASS_LABEL[x], levels = CL_CLASS_LABEL[c("tot", CL_CLASS)])

# 1-2. Industry rates by class and year (small multiples, one line each)
y <- rd("industry_rates_by_year.csv")
y <- y[y$year <= 2024, ]
y$cls <- cls_lab(y$class)
p1 <- ggplot(y, aes(year, 100 * nco8_share)) + band + geom_line(colour = SLOT[1], linewidth = 0.7) +
  facet_wrap(~cls, ncol = 3, scales = "free_y") + theme_cl +
  labs(title = "Charge-offs over the next 8 quarters, % of the class's loans",
       subtitle = "All banks summed, by the year the loans were measured. Grey: stress years 1989-91 and 2007-10.",
       x = NULL, y = NULL)
save(p1, "class_chargeoffs.png")
y01 <- y[y$year >= 2001, ]   # 30-89 days past due is reported from 2001
p2 <- ggplot(y01, aes(year, loss8)) + band01 + geom_hline(yintercept = 1, colour = "#b5b4ad", linewidth = 0.3) +
  geom_line(colour = SLOT[2], linewidth = 0.7) +
  facet_wrap(~cls, ncol = 3, scales = "free_y") + theme_cl +
  labs(title = "Loss rate L: 8-quarter charge-offs per $ of problem loans (90+ / nonaccrual + roll x 30-89)",
       subtitle = "All banks summed, by year, 2001-2024. Scales differ by panel: consumer runs near 3, farmland near 0.05. Grey line = 1.",
       x = NULL, y = NULL)
save(p2, "class_loss_rate.png")
p3 <- ggplot(y01, aes(year, roll)) + band01 + geom_line(colour = SLOT[3], linewidth = 0.7) +
  facet_wrap(~cls, ncol = 3) + theme_cl +
  labs(title = "Roll rate r: new 90+ / nonaccrual next quarter per $ of 30-89 days past due",
       subtitle = "All banks summed, by year, 2001-2024. Same scale in every panel.", x = NULL, y = NULL)
save(p3, "class_roll_rate.png")

# 3. Out of sample, industry total: predicted vs actual (default settings)
a <- rd("oos_industry_by_quarter.csv")
a <- a[is_default(a), ]
a$t <- (a$RISDATE %/% 10000) + ((a$RISDATE %% 10000) %/% 100 - 3) / 12
SER <- c(actual = "Actual", bank_cls = "Bank's own rates by class (chosen)",
         ind_cls = "Industry by class", thumb = "Rule of thumb: 90% of nonaccrual")
long <- do.call(rbind, lapply(names(SER), function(s) data.frame(t = a$t, v = 100 * a[[s]] / a$ln, s = SER[[s]])))
long$s <- factor(long$s, levels = SER)
p4 <- ggplot(long, aes(t, v, colour = s)) + band01 + geom_line(linewidth = 0.7) +
  scale_colour_manual(values = c(INK, SLOT[1], SLOT[2], SLOT[4]), name = NULL) + theme_cl +
  labs(title = sprintf("Predicted vs actual charge-offs over the next %d quarters, %% of loans (all banks in the test)", CL_PARAMS$H),
       subtitle = "Out of sample: each quarter's prediction uses only outcomes known at that quarter.",
       x = "Quarter the prediction is made", y = NULL)
save(p4, "oos_industry.png", h = 5.5)

# 4. Out of sample error by model and period (default settings)
m <- rd("oos_metrics.csv")
m <- m[is_default(m), ]
m$period <- factor(m$period, levels = unique(m$period))
SHORT <- c(thumb = "90% of nonaccrual", ind_tot = "Industry, all loans", ind_cls = "Industry by class",
           bank_tot = "Own, all loans", bank_cls = "Own by class", blend_tot = "Own all-loans + industry blend",
           blend_cls = "Own by class + industry blend")
m$model <- factor(SHORT[m$model], levels = rev(SHORT))
m$best <- as.character(ave(m$mae_bp, m$period, FUN = function(v) v == min(v)) == 1)
p5 <- ggplot(m, aes(mae_bp, model, fill = best)) + geom_col(width = 0.7) +
  geom_text(aes(label = round(mae_bp)), hjust = -0.15, size = 3, colour = INK) +
  facet_wrap(~period, nrow = 1) + scale_fill_manual(values = c(`FALSE` = "#9ec5f4", `TRUE` = SLOT[1]), guide = "none") +
  scale_x_continuous(expand = expansion(mult = c(0, 0.25))) + theme_cl +
  labs(title = "Average error per bank, basis points of loans (lower is better; dark = best in the period)",
       subtitle = sprintf("Predicted vs actual net charge-offs over the next %d quarters, out of sample.", CL_PARAMS$H),
       x = NULL, y = NULL)
save(p5, "oos_error.png", w = 12, h = 4.5)

# 5. UFB quarter by quarter: equity after hidden losses / assets
u <- rd("score_ufb.csv")
u$t <- factor(sprintf("%dQ%d", u$quarter %/% 10000, (u$quarter %% 10000) %/% 300))
ul <- rbind(data.frame(t = u$t, v = u$adj_eq_rate, s = "After rate hidden loss (current score)"),
            data.frame(t = u$t, v = u$adj_eq_comb, s = "After rate + credit hidden loss"))
p6 <- ggplot(ul, aes(t, v, colour = s, group = s)) + geom_hline(yintercept = 0, colour = INK, linewidth = 0.3) +
  geom_line(linewidth = 0.7) + geom_point(size = 2.5) +
  scale_colour_manual(values = c(SLOT[1], SLOT[2]), name = NULL) + theme_cl +
  labs(title = "United Fidelity Bank: equity after hidden losses, % of assets",
       subtitle = "Failed 2026-11-27. The credit part appears only in the 2026 Q3 report, when nonaccrual loans jumped to $2.2B.",
       x = NULL, y = NULL)
save(p6, "ufb.png", h = 4.5)

# 6-8. Regimes (regimes.R)
ri <- rd("regime_indicators.csv")
ri <- ri[ri$year <= 2025, ]   # 2026 has no Q4 yet
REG_FROM <- c(1984, 1992, 2007, 2012, 2020, 2022)
REG_SHORT <- c("S&L", "calm", "GFC", "calm, low rates", "COVID", "rising rates")
rb <- data.frame(x0 = REG_FROM, x1 = c(REG_FROM[-1], 2026), lab = REG_SHORT)
rb$fill <- rep(c("#f1f0ec", "#ffffff"), length.out = nrow(rb))
ind_long <- rbind(
  data.frame(year = ri$year, v = 100 * ri$nco_rate, m = "Net charge-offs, % of loans"),
  data.frame(year = ri$year, v = 100 * ri$serious_share, m = "90+ days late or nonaccrual, % of loans (Q4)"),
  data.frame(year = ri$year, v = 100 * ri$p3_share, m = "30-89 days late, % of loans (Q4; reported from 2001)"),
  data.frame(year = ri$year, v = ri$failures, m = "Failures and assistance, number"),
  data.frame(year = ri$year, v = ri$t10, m = "10-year Treasury, %"))
ind_long$m <- factor(ind_long$m, levels = unique(ind_long$m))
# regime names at each band's left edge, clear of the line peaks, in the top panel
lab <- data.frame(x = rb$x0 + 0.2, lab = rb$lab, m = factor(levels(ind_long$m)[1], levels = levels(ind_long$m)))
p7 <- ggplot(ind_long, aes(year + 0.5, v)) +
  geom_rect(data = rb, aes(xmin = x0, xmax = x1, ymin = -Inf, ymax = Inf, fill = I(fill)), inherit.aes = FALSE) +
  geom_line(colour = SLOT[1], linewidth = 0.7, na.rm = TRUE) +
  geom_text(data = lab, aes(x, Inf, label = lab), vjust = 1.3, hjust = 0, size = 2.8, colour = INK, inherit.aes = FALSE) +
  facet_wrap(~m, ncol = 1, scales = "free_y") + theme_cl +
  labs(title = "The six regimes and the data behind their boundaries", x = NULL, y = NULL,
       subtitle = "All banks summed, by year. Bands: 1984-91, 1992-2006, 2007-11, 2012-19, 2020-21, 2022-26.")
save(p7, "regimes.png", w = 10, h = 10)

o <- rd("regime_oos.csv")
o <- rbind(o[o$set == "serious-only, all-loans models, H=8", ], o[o$set == "with 30-89, H=8" & o$model %in% c("bank_cls", "ind_cls", "blend_cls"), ])
o$panel <- ifelse(grepl("^serious", o$set), "Without 30-89 (all regimes)", "With 30-89 (2003 on)")
o$panel <- factor(o$panel, levels = c("Without 30-89 (all regimes)", "With 30-89 (2003 on)"))
REG_NAMES <- unique(rd("regime_oos.csv")$regime)   # in time order (regimes.R writes them so)
REG_NAMES <- REG_NAMES[order(as.integer(substr(REG_NAMES, 1, 4)))]
xl <- sprintf("%s\n%s\n%sk", o$as_of, REG_SHORT[match(o$regime, REG_NAMES)], round(o$bank_qtrs / 1000))
o$x <- factor(xl, levels = unique(xl[order(match(o$regime, REG_NAMES))]))
o$lab <- factor(SHORT[o$model], levels = SHORT)
p8 <- ggplot(o, aes(x, 100 * agg_bias, colour = lab, group = lab)) + geom_hline(yintercept = 0, colour = INK, linewidth = 0.3) +
  geom_line(linewidth = 0.6) + geom_point(size = 2.6) + facet_wrap(~panel, nrow = 1, scales = "free_x") +
  scale_colour_manual(values = setNames(SLOT[c(4, 2, 7, 1, 3, 5, 6)], SHORT), name = NULL) + theme_cl +
  labs(title = "Predicted vs actual charge-offs over the next 8 quarters, by regime: dollar bias, %",
       subtitle = "Below 0 = too low. Out of sample. Under each regime: the years the predictions were made, and thousands of bank-quarters.",
       x = NULL, y = NULL)
save(p8, "regime_bias.png", w = 12, h = 5.5)

b <- rd("regime_backtest.csv")
b <- b[(grepl("^A", b$group)) | (grepl("^C", b$group) & b$score %in% c("rate", "comb_base")), ]
SC <- c(eq_ta = "Reported equity / assets", cr_sonly = "After credit hidden loss (no 30-89)",
        rate = "After rate hidden loss (today's score)", comb_base = "After rate + credit hidden loss")
b$lab <- factor(SC[b$score], levels = SC)
b$panel <- ifelse(grepl("^A", b$group), "Credit piece alone, 1986 on", "Added to today's rate score, 2003 on")
b$panel <- factor(b$panel, levels = unique(b$panel))
bl <- sprintf("%s %s\n%d failed banks", sub(" .*", "", b$regime), REG_SHORT[match(b$regime, REG_NAMES)], b$failed_banks)
b$x <- factor(bl, levels = unique(bl[order(match(b$regime, REG_NAMES))]))
p9 <- ggplot(b, aes(x, auc, colour = lab)) + geom_hline(yintercept = 0.5, colour = "#b5b4ad", linewidth = 0.3) +
  geom_pointrange(aes(ymin = auc_lo90, ymax = auc_hi90), position = position_dodge(width = 0.5), size = 0.35) +
  facet_wrap(~panel, ncol = 1, scales = "free_x") +
  scale_colour_manual(values = setNames(SLOT[c(4, 1, 2, 7)], SC), name = NULL) + theme_cl +
  labs(title = "Failure backtest by regime: AUC with 90% range (1 = perfect, 0.5 = coin flip)",
       subtitle = "Fails within a year after the report is public. Under 20 failed banks: too few to conclude anything.",
       x = NULL, y = NULL)
save(p9, "regime_backtest.png", w = 12, h = 7)
