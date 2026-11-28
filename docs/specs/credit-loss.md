# Spec: credit losses the reports do not show yet (research study)

Status: research and design only (Daniel, 2026-11-28). Nothing here is
wired into a mart, the score or the app. The prototype in
`research/credit-loss/score.R` exists only to test the estimates.

## Why

United Fidelity Bank, fsb (CERT 29566, Evansville IN, $5.9B) failed on
2026-11-27. The FDIC estimates its loss at $1.83B (31% of assets), and the
buyer took a $2.6B discount on the assets. The losses were credit losses.
`hidden_loss` counts only rate losses (HTM securities, loans marked to
today's rates). It put UFB in the worst ~5%, and `run_stress` said it
survives a run. This study asks: can the call report estimate the credit
losses a bank has not yet recognized, simply and defensibly, and would
adding them have ranked failed banks worse ahead of failure?

## Results in one screen

1. **The bank's own rates beat industry rates.** Out of sample, 2003-2024,
   540,643 bank-quarters: the error per bank in predicting the next 8
   quarters' net charge-offs is 69 bp of loans with the bank's own rates by
   loan class, 75 with its own all-loans rate, 91 with industry rates by
   class, 98 with "90% of nonaccrual" and 129 with one industry rate.
   Rank correlation with what actually happened: 0.53 / 0.54 / 0.51 / 0.39
   / 0.48.
2. **Loan classes really differ.** Industry charge-offs per $ of problem
   loans (median year, 2001-2024): farmland 0.05, 1-4 family 0.12,
   multifamily 0.14, construction 0.16, nonfarm CRE 0.20, C&I 0.84, other
   0.86, consumer 3.15. Class detail cuts the industry model's error by
   30%, and the bank-own model's by 7% (lower error in 20 of 22 years).
3. **Blending toward industry is a tie at best, and loses where it should
   help.** Over all years the bank's own class rates (69 bp) edge the
   blend (71). The blend wins 13 of 22 single years by a few bp. But on
   banks with under 20 usable quarters, the case the blend is for, the
   bank's own rates win clearly (75 vs 80 bp; rank correlation 0.48 vs
   0.42). Recommendation: the bank's own rates by class, falling back to
   the industry class rate only where the bank has no usable history for
   that class.
4. **Size: conservative, not aggressive.** Per bank, the chosen model is
   unbiased on average (-7 bp). In dollars it predicts 25% less than
   actually gets charged off (card lenders lose more than their problem
   loans; the cap below). In stress years it is 31% low, in 2011-19 8%
   high. For failed banks it finds a median 23% of the loss their last
   report did not show.
5. **It lags.** Rates learn from realised charge-offs, so they trail the
   cycle by about 1.5 years: too low going into 2008, too high in 2011-13
   (`oos_industry.png`).
6. **Backtest (511 failed banks, 1997-2026).** AUC rises from 0.919 (rate
   hidden loss) to 0.943 (rate + credit). With a flag at "equity after
   hidden losses below 2% of assets", failed banks flagged go from 273 to
   443 and the share of flags that failed within a year from 6.7% to
   14.8%, while non-failing bank-quarters flagged go from 0.9% to 1.2%.
   Almost all of the gain is 2008-2012.
7. **UFB: caught one report before failure, not earlier.** Through 2026 Q2
   it reported only $16M of nonaccrual loans against an $82M allowance, so
   nothing is hidden. The Q3 report (public about 2 weeks before failure)
   shows $2,159M of nonaccrual loans (71% of loans), a $362M charge-off
   and a $6M allowance. Credit hidden loss: $2.14B. With the rate piece,
   $2.31B, against $2.22B actually unshown (FDIC loss plus reported
   equity). UFB moves from the 4.8th percentile to the worst bank.

## Data

All from the FDIC API (`/banks/financials`), $ thousands, every bank,
1984 Q1 to 2026 Q3 (171 quarters).

| What | Fields | From | Notes |
|---|---|---|---|
| 30-89 days past due, still accruing | `P3LNLS`, `P3<class>` | **2001 Q1** | Not in the API before 2001 (`P3ASSET` too). So every rate that uses 30-89 starts in 2001 and the 1989-91 stress cannot be tested |
| 90+ days past due, still accruing | `P9LNLS`, `P9<class>` | 1984 (total), 1991 (classes) | RC-N column B |
| Nonaccrual | `NALNLS`, `NA<class>` | 1984 / 1991 | RC-N column C. A loan is in at most one of the three columns |
| Net charge-offs, quarter | `NTLNLSQ`, `NTRERESQ`, `NTREAGQ`, `NTCIQ`, `NTCONQ` | 1984 / 1990 | Quarterly fields |
| Net charge-offs, year to date | `NTRECONS`, `NTREMULT`, `NTRENRES` | 1990 | No quarterly field. Differenced, see below |
| Allowance (ALLL / ACL on loans) | `LNATRES` | 1984 | RC item 4.c |
| Loan balances | `LNLSGR`, `LN<class>` | 1984 / 1991 | |
| Failures, FDIC loss estimate | `/banks/failures` `COST` | 1934 | UFB is not in the API's list yet (checked 2026-11-28): hand-entered in `score.R` |

Classes: construction (`RECONS`), multifamily (`REMULT`), nonfarm
nonresidential CRE (`RENRES`), 1-4 family incl. home equity (`RERES`),
farmland (`REAG`), C&I (`CI`), consumer (`CON`: cards, auto, other), and
**other** = total minus the seven (farm production loans, leases, loans to
depositories and governments, foreign-office real estate). Farm production
has its own past-due lines, but only about 80 large banks file them, so it
stays in "other". Agriculture is therefore farmland only.

Only the totals are in the pipeline's raw files. The class fields were
pulled once by `research/credit-loss/01_pull_classes.R` into a gitignored
cache (239 requests, ~17 minutes). It uses the pipeline's own
`pull_quarter()` and throttle, with no pipeline change. That breaks the
"research fetches nothing" rule of `research-pipeline.md`, so if this goes
ahead, the 40 fields belong in `RESEARCH_NEEDS` (open question 6).

Data handling, all counted in `calibrate.txt`:

- **Year-to-date differencing** (construction, multifamily, nonfarm CRE
  only). CLAUDE.md bans it for the app because restatements break it.
  Here it is checked: the three differenced quarters must add up to
  `NTREQ - NTRERESQ - NTREAGQ - NTREFORQ`, all quarterly fields. 1,492 of
  1,100,251 bank-quarters (0.14%) miss by more than $5K and become NA.
- **A class the form does not break out** (farmland on the OTS thrift
  report before 2012) gets 0 in its own columns; its loans are in the total
  and so land in "other". This is not "missing becomes 0": the dollars
  are still counted.
- **"Other" is a remainder.** Past-due parts add up to the total exactly.
  Loan balances by class can exceed `LNLSGR` by a fraction of a percent
  (gross vs net of unearned income). A remainder below -max($5K, 2% of
  loans) is NA.
- Banks that merge or fail drop out before their 8-quarter outcome is
  known, so those windows are not used. The industry rates therefore miss
  the worst banks' last losses (the FDIC takes them). The failed-bank
  check below measures what that costs.

## Method

Every rate is a plain ratio of sums: no fitting, no regression. Per bank
(or for all banks summed, the "industry"), per loan class:

```
S        = 90+ days past due + nonaccrual            ("serious")
P3       = 30-89 days past due
NCO(t)   = net charge-offs in quarter t
F_H(t)   = NCO(t+1) + ... + NCO(t+H)                 (H = 8)

new serious   N(t+1) = max(0, S(t+1) - S(t) + NCO(t+1))
roll rate     r = sum N(t+1) / sum P3(t)                    over quarters t <= T-1
loss rate     L = sum F_H(t) / sum [S(t) + r x P3(t)]       over quarters t <= T-H
trend         rate = w x (last K = 8 quarters) + (1 - w) x (all quarters),  w = 0.5
caps          r in [0, 1];  L in [0, L_MAX],  L_MAX = 1
expected loss EL(T) = sum over classes of  L_c x [S_c(T) + r_c x P3_c(T)]
credit hidden loss  = max(0, EL - allowance)
```

In words:

- **Roll rate:** of each dollar 30-89 days late, how many cents become
  90+ or nonaccrual next quarter. "New serious" is the rise in the serious
  stock plus what was charged off out of it.
- **Loss rate:** for each dollar of problem loans today, how many cents
  get charged off over the next 8 quarters. A 30-89 dollar counts as r
  dollars.
- **Trend:** half the last 2 years of known outcomes, half the bank's
  whole history.
- **No history:** a class with no usable history at the bank uses the
  industry rate for that class, applied to the bank's own balances.

Every rate at quarter T uses only outcomes known at T. The loss rate
needs 8 quarters of charge-offs, so its newest input is 8 quarters old.
The same function gives the out-of-sample test and today's number
(`research/credit-loss/rates.R`).

### Assumptions, each explicit

1. **All new serious loans come through 30-89.** Loans that jump from
   current straight to nonaccrual (UFB in Q3) push the roll rate up, to
   the cap of 1. Cures out of serious are not seen: the call report has
   stocks, not flows, so r is a net rate.
2. **L is not a severity.** It counts all charge-offs in the next 8
   quarters, including those on loans that were current at T. That is why
   consumer L is about 3: cards charge off fast while little sits in 90+.
   Call reports cannot split cures from losses, so a true severity (loss
   per defaulted dollar) is not identifiable. This also answers Daniel's
   90%: per $ of serious loans, real-estate classes charged off 0.1-0.5 in
   8 quarters in calm years and 0.6-0.8 in 2007-10 (many nonaccrual loans
   are already written down to collateral value). "90% of nonaccrual" is
   the worst-performing model here (MAE 98 bp, rank correlation 0.39).
3. **L <= 1** ("a dollar of problem loans predicts at most a dollar of
   loss") keeps EL below the problem loans, and so below the loan book, even
   when a bank's recent history explodes (UFB). Tested against L <= 2:
   per-bank error +16%, dollar bias -25% becomes +6% (open question 2).
4. **Horizon 8 quarters**, about how long problem loans take to resolve.
   4 quarters is more accurate (33 vs 69 bp) and unbiased in dollars
   (-7%), but it leaves out losses that come in year 2.
5. **Trend weight w = 0.5.** Error is flat in w (69.7 / 69.0 / 68.9 bp
   for w = 0 / 0.5 / 1). Rank correlation rises with w (0.50 / 0.53 /
   0.55). The middle is the least surprising choice.
6. **Thin history.** Daniel's rule was to blend toward industry by class
   with z = min(1, n / 20), n = the bank's quarters with problem loans and a
   known outcome. It was tested: a tie overall, and worse on the thin
   histories it is meant for (point 3 of the results). So the model keeps z
   only as a flag (z < 1 = "thin history") and blends nothing.
7. **The allowance covers the whole book** (CECL: lifetime losses on all
   loans; before 2020, incurred losses). Comparing it with an EL that also
   counts every future charge-off (assumption 2) is like for like.
8. **Failure label, as in `research/backtest`:** FAILURE + ASSISTANCE from
   1997, a failure within 365 days after the report is public (quarter
   end + 45 days). UFB is added by hand.

## Double counting

- **The allowance is already out of equity.** The provision is an expense
  (Call Report Schedule RI item 4), so it lowers net income and retained
  earnings (RC item 26.a) and so `EQTOT`. The allowance itself is a contra-asset (RC item 4.c,
  netted from loans in 4.d). The allowance roll-forward (RI-B Part II) is
  beginning + provisions - net charge-offs = ending: a charge-off moves
  loss from the allowance to the loan, and touches equity only through
  the provision that funded it. So the only loss equity does not show yet is
  `max(0, EL - allowance)`. A bank whose allowance exceeds its EL gets 0, not
  a credit.
- **Tier 1:** under the capital rule the allowance (ALLL, or AACL under
  CECL) is not part of CET1 or Tier 1. CET1 is common stock and surplus,
  retained earnings, AOCI and qualifying minority interest, less
  deductions (12 CFR 324.20(b); the same in 12 CFR 3.20 for OCC banks and
  217.20 for Fed members). The allowance counts only in Tier 2, up to
  1.25% of standardized risk-weighted assets (12 CFR 324.20(d)(3)).
  Provisions reach Tier 1 through retained earnings. Our score uses
  `EQTOT`, not Tier 1, so the Tier 2 add-back plays no part. (Citations are
  from the rule text as known; the eCFR and FFIEC pages could not be
  fetched in this session. Check before quoting.)
- **The rate piece.** The loan maturity buckets that `hidden_loss` marks
  to market (RC-C memo 2) exclude nonaccrual loans, so most of the credit
  piece's base is not in the rate piece. Only 30-89 and 90+ accruing loans
  are in both. Bound at 2026 Q3, across banks with a credit hidden loss:
  `min(credit hidden, rate loss per $ of loans x (30-89 + 90+))` = $31M,
  0.5% of the $6.1B credit hidden loss. Ignored.
- **Not covered at all:** credit losses on securities, foreclosed real
  estate (OREO), off-balance-sheet commitments, fraud.

## Calibrated rates (industry, all banks summed; `calibrate.txt`)

Roll rate r, then loss rate L, by when the stocks were measured:

| Class | r calm 01-06 | r stress 07-10 | r calm 11-19 | r 20-24 | L calm 01-06 | L stress 07-10 | L calm 11-19 | L 20-24 | L median year [p10-p90] |
|---|---|---|---|---|---|---|---|---|---|
| All loans | 0.23 | 0.51 | 0.19 | 0.29 | 1.23 | 1.04 | 0.52 | 0.95 | 0.89 [0.44-1.60] |
| Construction | 0.26 | 0.90 | 0.31 | 0.33 | 0.82 | 0.67 | 0.11 | 0.12 | 0.16 [-0.04-0.93] |
| Multifamily | 0.31 | 0.78 | 0.30 | 0.58 | 0.34 | 0.59 | 0.11 | 0.38 | 0.14 [0.00-0.75] |
| Nonfarm CRE | 0.27 | 0.59 | 0.29 | 0.69 | 0.21 | 0.56 | 0.16 | 0.35 | 0.20 [0.09-0.63] |
| 1-4 family | 0.12 | 0.42 | 0.10 | 0.14 | 0.49 | 0.64 | 0.11 | -0.01 | 0.12 [-0.02-0.95] |
| Farmland | 0.35 | 0.59 | 0.51 | 0.38 | 0.07 | 0.30 | 0.07 | 0.03 | 0.05 [0.03-0.29] |
| C&I | 0.41 | 0.75 | 0.52 | 0.44 | 0.85 | 1.27 | 0.74 | 0.80 | 0.84 [0.50-1.64] |
| Consumer | 0.40 | 0.55 | 0.42 | 0.41 | 3.08 | 3.37 | 2.89 | 3.37 | 3.15 [2.40-4.08] |
| Other | 0.22 | 0.47 | 0.22 | 0.24 | 0.71 | 0.71 | 0.75 | 0.80 | 0.86 [0.43-1.15] |

What these show (charts: `class_chargeoffs.png`, `class_loss_rate.png`,
`class_roll_rate.png`):

- **Roll rates double in stress**, in every real-estate class
  (construction 0.26 to 0.90).
- **The real-estate loss rate is set by timing, not by the class.** It
  peaks as a downturn starts (problem stocks still small, charge-offs
  arriving) and falls once the stock has piled up. For all loans: 3.4 in
  2007, 0.6 in 2010. This is the 1.5-year lag in result 5.
- **Charge-offs per $ of loans in the worst year:** construction 8%,
  consumer 12.5%, 1-4 family 4%, C&I 4%, multifamily 2.6%, farmland 0.8%.
  Multifamily and nonfarm CRE rose again in 2022-24.
- **Banks differ from each other** as much as classes do. Among banks
  with 20+ quarters of history, the middle half has an all-loans L of
  0.23-0.61 and an r of 0.16-0.39. Which is why the bank's own rates win.

## Out-of-sample test (`oos.txt`, `oos_error.png`, `oos_industry.png`)

At every quarter 2003 Q1 - 2024 Q3, each model predicted each bank's next
8 quarters of net charge-offs from data known then. Banks with at least
$5M of loans, the same bank-quarters for every model. Error is (predicted
- actual) / loans, in basis points.

H = 8, w = 0.5, L <= 1:

| Model | Dollar bias, all | per-bank MAE, all | calm 03-06 | stress 07-10 | calm 11-19 | 20-24 | thin history |
|---|---|---|---|---|---|---|---|
| 90% of nonaccrual | -39% | 98 | 66 | 138 | 109 | 67 | 88 |
| Industry, all loans | +10% | 129 | 104 | 191 | 131 | 76 | 122 |
| Industry by class | -17% | 91 | 60 | 158 | 89 | 47 | 84 |
| Own, all loans | -11% | 75 | 54 | 131 | 70 | 39 | 80 |
| **Own by class (chosen)** | **-25%** | **69** | **49** | **127** | **61** | **38** | **75** |
| Own all-loans, blended to industry by class (Daniel's rule) | -11% | 75 | 56 | 130 | 69 | 39 | 81 |
| Own by class, blended | -24% | 71 | 55 | 126 | 62 | 38 | 80 |

Dollar bias of the chosen model by period: -50% (2003-06), -31% (2007-10),
+8% (2011-19), -53% (2020-24). Its per-bank mean bias is -7 bp (in
stress -54 bp, in 2011-19 +26 bp). With L <= 2: dollar bias +6% overall,
+4% in 2007-10, +40% in 2011-19, and the error per bank grows to 80 bp.

Granularity, summed up:

- **Bank's own rates beat industry rates.** Own by class beats industry by
  class in every period, by 11% (thin histories) to 31% (2011-19).
- **Class detail.** It helps industry rates a lot (error 129 to 91; better
  in 22 of 22 years) and the bank's own rates a little (75 to 69; better
  in 20 of 22 years).
- **Blending toward industry** ties with own by class: 0-6 bp apart in
  every period, blend lower in 13 of 22 single years at w = 0.5 (in 6 of 22
  at w = 0). It is worse on thin histories (75 vs 80 bp).

## Prototype score and backtest (`score.txt`)

`adjusted equity = (EQTOT - rate hidden loss - credit hidden loss) / assets`,
using `hidden_loss_history` for the rate piece and the out-of-sample
credit EL above. 605,694 bank-quarters with both pieces, 1997-2026.

| Era | Failed banks | AUC: reported equity | AUC: rate only (today) | AUC: credit only | AUC: rate + credit | Worst 5% catches, today / combined | Flag < 2%: caught, today / combined | Flag false rate, today / combined |
|---|---|---|---|---|---|---|---|---|
| all | 511 | 0.915 | 0.919 | 0.941 | 0.943 | 473 / 478 | 273 / 443 | 0.9% / 1.2% |
| 1997-2007 | 22 | 0.742 | 0.749 | 0.776 | 0.784 | 7 / 12 | 3 / 4 | 0.0% / 0.1% |
| 2008-2012 | 442 | 0.920 | 0.923 | 0.950 | 0.950 | 413 / 416 | 222 / 393 | 0.1% / 1.2% |
| 2013-2021 | 69 | 0.966 | 0.965 | 0.972 | 0.972 | 66 / 66 | 42 / 53 | 0.1% / 0.2% |
| 2022-2026 | 14 | 0.788 | 0.853 | 0.792 | 0.865 | 10 / 11 | 8 / 10 | 5.5% / 5.5% |

Flag precision (share of flags that failed within a year): 6.7% today,
14.8% combined, 30.8% credit only. Before 2003 the credit piece uses short
histories (30-89 starts in 2001). The 2022-26 false rate is high because
the 2022-23 rate shock put many banks under 2% on the rate piece alone. The
credit piece adds few flags there. Restated figures (spec trap 10) apply
here as in the main backtest.

**Failed banks against the FDIC's loss estimate** (582 failures 2000-2026
with a `COST` and a report within 200 days of failure; median [IQR]):

| Era | FDIC loss / serious loans at the last report | Charge-offs in the last 8 quarters / serious 8 quarters before | Share of unshown loss (FDIC loss + equity) our credit piece finds | Rate + credit |
|---|---|---|---|---|
| all | 2.08 [1.24-3.26] | 1.92 [0.67-5.13] | 0.23 [0.06-0.44] | 0.24 [0.07-0.45] |
| 2008-2012 (465) | 2.04 [1.28-3.13] | 2.35 [1.00-6.56] | 0.29 [0.11-0.48] | 0.29 [0.11-0.48] |
| 2013-2026 (85) | 2.63 [1.26-5.14] | 0.35 [0.20-0.98] | 0.01 [0.00-0.14] | 0.04 [0.00-0.16] |

The FDIC's loss is typically twice the problem loans the bank still
reported. Even writing off every reported problem loan at 100% would
explain only half of it: failing banks under-report problems, and the
FDIC's cost also includes resolution costs and the lost franchise. The
estimate overshoots the unshown loss at 24 of 582 banks. So it is
conservative, as Daniel asked, and most of a failing bank's loss stays
invisible to any method built on reported past-due loans.

**2026 Q3 (newest quarter):** 183 of 4,267 banks have a credit hidden
loss, 45 above 1% of assets, $6.1B industry-wide (the rate piece: $554B).
The worst-5% list changes by 3 banks in and 3 out. The top of the
combined list is UFB, then the same rate-driven names as today.

## UFB quarter by quarter (`score_ufb.csv`, `ufb.png`; $M)

| Quarter | Equity | 90+ / nonaccrual | 30-89 | Allowance | r own | L own | EL own by class | EL industry by class | Credit hidden | Rate hidden | Adj. equity, rate only | Adj. equity, combined | Percentile, rate / combined |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2024Q3 | 600.2 | 20.4 | 9.9 | 52.9 | 0.35 | 0.12 | 1.9 | 12.8 | 0 | 381.7 | 3.42% | 3.42% | 3.3 / 3.4 |
| 2024Q4 | 597.1 | 18.0 | 7.0 | 63.9 | 0.32 | 0.12 | 0.6 | 12.9 | 0 | 472.8 | 1.96% | 1.96% | 4.2 / 4.3 |
| 2025Q1 | 599.1 | 19.3 | 3.5 | 75.5 | 0.30 | 0.12 | 0.5 | 13.2 | 0 | 456.1 | 2.26% | 2.26% | 3.8 / 3.9 |
| 2025Q2 | 604.5 | 20.7 | 10.6 | 81.4 | 0.32 | 0.12 | 0.5 | 18.2 | 0 | 417.1 | 2.94% | 2.94% | 4.6 / 4.7 |
| 2025Q3 | 621.8 | 29.1 | 11.6 | 81.9 | 0.39 | 0.11 | 0.7 | 23.1 | 0 | 327.1 | 4.69% | 4.69% | 4.2 / 4.3 |
| 2025Q4 | 648.8 | 22.1 | 6.6 | 81.8 | 0.34 | 0.11 | 0.6 | 16.4 | 0 | 259.5 | 6.18% | 6.18% | 7.1 / 7.4 |
| 2026Q1 | 643.9 | 16.4 | 7.1 | 81.8 | 0.34 | 0.11 | 0.7 | 12.8 | 0 | 259.1 | 6.08% | 6.08% | 7.5 / 7.8 |
| 2026Q2 | 652.5 | 16.7 | 6.2 | 81.7 | 0.34 | 0.11 | 0.6 | 13.1 | 0 | 262.6 | 6.00% | 6.00% | 7.8 / 8.1 |
| 2026Q3 | 389.7 | 2,160.8 | 16.0 | 6.3 | 1.00 | 1.00 | 2,143.8 | 950.9 | 2,137.5 | 172.9 | 3.66% | -32.47% | 4.8 / 0.0 |

(r and L here are the bank's all-loans rates. The EL is by class.)

- **Before Q3 nothing was hidden.** UFB's book was 90% multifamily, and
  nonaccrual stayed under 1% of loans. Its allowance ($82M, 2.4% of loans)
  exceeded any EL the reported problem loans support.
- **The Q3 report shows the loss.** On its own Q3 history (the jump in
  nonaccrual and the $362M charge-off), UFB's rates hit both caps, and the
  credit hidden loss is $2.14B. Industry multifamily rates would say
  $0.95B. "90% of nonaccrual" would say $1.94B. Actual unshown loss:
  $2.22B (FDIC $1.83B + equity $0.39B). The buyer's discount was $2.6B.
- **The rate piece fell from $263M to $173M in Q3**, because the newly
  nonaccrual loans left the maturity buckets. That is the double-count
  rule working as described above.
- The credit view adds no early warning for UFB. The earlier signal was
  the rate piece (worst 2-8% for two years), together with a multifamily
  concentration that the class data show (open question 5).

## Open questions for Daniel

1. **Model choice.** The data favour the bank's own rates by class. The
   blend toward industry ties overall and loses on thin histories. Keep
   z < 1 only as a "thin history" flag, as proposed? Or keep your blend
   rule anyway, since it is the more familiar design and costs only 2 bp
   overall?
2. **The loss-rate cap.** L <= 1 is conservative (dollars -25%, credit
   cards under-counted). L <= 2 is about right in dollars but 16% noisier
   per bank, and overshoots in calm years. A cap per class (consumer and
   C&I above 1, real estate at 1) is a one-line option, not tested yet.
3. **Horizon.** 8 quarters (now) or 4 (more accurate and unbiased, but
   smaller)?
4. **The 1.5-year lag.** A straight-line trend on the bank's last 4-8
   quarters of serious loans is the one extra step the brief allows. Worth
   testing next?
5. **Concentration.** UFB's warning signs were a single-class book
   (multifamily, 90%) and rate losses, not past-due loans. Should "share of
   loans in the class with the worst stress loss rate" be its own line,
   instead of being forced into an expected loss?
6. **Pipeline fields.** If this goes ahead, add the 40 class fields to
   `RESEARCH_NEEDS` (one 171-quarter backfill) so the study reruns from
   the releases, and drop `01_pull_classes.R`.
7. **Your 90% severity.** The call report cannot tell cures from losses,
   so a true severity cannot be measured. Measured "charge-offs per $ of
   serious" is 0.1-0.8 for real estate. Is your 90% a loss given default
   on loans that actually go to resolution? If so, it measures something
   different, and the two can sit side by side.
8. **Before 2001.** There is no 30-89 field, so the 1989-91 crisis cannot
   test the roll step. A serious-only variant (no roll) could reach back to
   1991 if that test matters.

## Files

`research/credit-loss/`: `01_pull_classes.R` (one-off pull), `load.R`
(panel), `rates.R` (the formulas), `calibrate.R`, `oos.R`, `score.R`,
`chart.R`, their `*.txt` summaries and PNGs. Full tables are in `out/`
(gitignored). Order: pull, calibrate, oos, score, chart (about 2, 7, 1 and
1 minutes).
