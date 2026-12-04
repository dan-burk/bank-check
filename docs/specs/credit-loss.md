# Spec: credit losses the reports do not show yet (research study)

Status: research and design only; model, horizon and cap decided (Daniel,
2026-12-02), prototype defaults set and rerun 2026-12-03. Started
2026-11-28. Nothing here is
wired into a mart, the score or the app. The prototype in
`research/credit-loss/score.R` exists only to test the estimates. Second
pass (same day): every result by rate and credit regime, with sample
sizes, plus three tested and rejected fixes for the lag ("By regime").
Third pass (2026-12-02): Daniel settled the model (own rates by class) and
the horizon (H = 4). The loss-rate cap and the thin-history rule were
tested by regime ("Loss cap and thin history, Dec 2"). Daniel then
approved cap B (Dec 2), and the prototype now defaults to it: own rates by
class, H = 4, cap B, thin history flagged only (`CL_PARAMS` in `rates.R`).
`oos.R` and `score.R` were rerun on those defaults (Dec 3; "Defaults
rerun, Dec 3"). Sections before "Loss cap" still report the settings of
their time (H = 8, L <= 1); `regimes.R` pins those settings.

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

"Error" below is the mean absolute error per bank, in basis points (bp)
of loans, predicting the next 8 quarters' net charge-offs out of sample.
"Bias" is total predicted ÷ total actual − 1, in dollars. Bank-quarter
counts are large, but they overlap: the same bank appears every quarter
with overlapping 8-quarter windows. So the effective sample is much
smaller than the count, and the error figures carry no confidence range
(see "What we cannot conclude").

1. **Which method wins is stable across regimes; how big the estimate is
   is not.**
   - The bank's own rates by class give the lowest error in every regime
     with class data (1993 on). The same blended toward industry ties it
     (within 1 bp) everywhere except 2003-06, where the bank's own is 6 bp
     better. Industry by class is 19-35% worse with 30-89
     (5-19% worse without it), and "90% of nonaccrual" is never best.
   - Only in 1986-91 (all-loans data, at most 7 years of history per
     bank) does the bank's own rate merely tie industry on error: 143 vs
     141 bp, 285,154 bank-quarters. It still ranks banks better
     (correlation 0.50 vs 0.43).
2. **Bias swings by regime, and today is the worst.** Dollar bias of the
   chosen model (own by class, with 30-89; the bank-quarter count is
   beside each):

   | Predictions made in | Bias | Count |
   |---|---|---|
   | 2003-06 | -50% | 129,950 |
   | 2007-11 | -18% | 146,575 |
   | 2012-19 | -7% | 179,417 |
   | 2020-21 | -24% | 36,940 |
   | 2022-24 | -63% | 47,761 |

   In 2022-24 it is -45% even for banks under $1B of loans. Over 4
   quarters (2022-25, 66,102 bank-quarters) it is -33%. **Today the
   credit estimate is a floor, not an estimate.** Its ranking still
   works: correlation 0.48 in 2022-24, about the same as the calm years.
3. **Where it breaks:**
   - **Turning points.** Predictions made in 2006-08 came out 74% low
     (93,088 bank-quarters): the problem loans did not exist yet.
   - **COVID.** Forbearance and stimulus pushed 30-89 and charge-offs to
     record lows in 2021. Ranking power fell to its weakest (correlation
     0.37), and the 4-quarter bias flipped to +21%.
   - **Today.** Charge-offs per $ of problem loans went from 0.5-0.7
     (2020-21) to 1.4-1.6 (2022-24), and rates built on 8-quarter-old
     outcomes have not caught up.
4. **None of the three simple fixes for the lag survived** the rules fixed
   in advance (recent quarters only; a floor at the current charge-off
   pace; a trigger when problem loans double).
   - The run-rate floor is the only one that helps today: 2022-24 error
     39 → 35 bp, bias -63% → -34%.
   - But it raises error by 11-22% and false flags by up to 2.6 times in
     the other regimes, so it is rejected.
5. **The failure backtest helps where failures are many, and says nothing
   where they are few.** Credit piece vs reported equity (AUC, 90% range
   from resampling failed banks):
   - 1986-91 (1,496 failed banks): 0.954 [0.950-0.958] vs 0.939
     [0.935-0.944].
   - 2007-11 (482): 0.941 [0.931-0.950] vs 0.911 [0.899-0.921].
   - 1992-2006 (230) and 2012-19 (99): small gains, overlapping ranges.
   - 2020-21 (2 failed banks) and 2022-26 (14; 0.70 vs 0.70, range
     0.57-0.82): **too few to conclude anything.**
   - The price, at "equity after hidden losses < 2% of assets": false flags
     rise from 0.1% of healthy bank-quarters to 0.3% (1992-2006), 1.2%
     (2007-11) and 0.4% (2012-19), and from 1.1% to 2.9% in 1986-91.
6. **Classes really differ** (industry charge-offs per $ of problem loans,
   median year 2001-2024): farmland 0.05, 1-4 family 0.12, multifamily
   0.14, construction 0.16, nonfarm CRE 0.20, C&I 0.84, other 0.86,
   consumer 3.15.
7. **UFB is the "allowance far below problem loans" case.** Raw 2026 Q3:
   - Nonaccrual $2,159.1M of $3,059.4M loans (70.6%), against an
     allowance of $6.3M: 0.29% of the nonaccrual. Only 0.08% of banks with
     problem loans that quarter had lower coverage; the median bank's
     allowance is 2.0 times its problem loans.
   - The allowance does not roll forward: $81.7M (Q2) + $319.0M provision
     − $362.5M net charge-offs = $38.3M, not $6.3M. That is $31.9M the
     fields we hold do not explain.
   - Because the allowance is almost zero, nearly the whole expected loss
     ($2.14B) counts as hidden. Rate + credit: $2.31B, against the $2.22B
     the report did not show (FDIC loss $1.83B + equity $0.39B).
   - This shows only in that last report, about 2 weeks before failure.
     Through Q2, UFB reported $16M of nonaccrual against an $82M allowance,
     and no method built on reported past-due loans could have seen it.

8. **Loss cap (Dec 2, H = 4).** A per-class cap at the industry's
   90th-percentile yearly loss rate (out of sample) beats the flat L <= 1
   on per-bank error in every regime (pooled 32.6 → 30.1 bp). Dollar bias
   improves pooled (-7% → +1%) and in 2022 on (-33% → -16%) but worsens in
   2007-10, 2011-19 and COVID. No cap doubles the error. With cap B,
   imputing industry rates for thin histories is worse (2007-25: 70.7 vs
   66.2 bp); without a sensible cap it helps. The cost: single-bank
   blowups such as UFB are capped hard.
9. **Defaults from Dec 2: own by class, H = 4, cap B** (Daniel approved).
   Rerun at 2026 Q3: UFB expected credit loss $2,143.8M → $539.0M;
   industry $87.0B → $78.0B; industry credit hidden loss $6.1B → $0.84B.
   The figures in points 1-7 are from H = 8, L <= 1.

## Data

All from the FDIC API (`/banks/financials`), $ thousands, every bank,
1984 Q1 to 2026 Q3 (171 quarters).

| What | Fields | From | Notes |
|---|---|---|---|
| 30-89 days past due, still accruing | `P3LNLS`, `P3<class>` | **2001 Q1** | Not in the API before 2001 (`P3ASSET` too). So every rate that uses 30-89 starts in 2001. Before that only the serious-only variant (no roll step) can be tested |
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
F_H(t)   = NCO(t+1) + ... + NCO(t+H)                 (H = 4 from Dec 2; 8 before)

new serious   N(t+1) = max(0, S(t+1) - S(t) + NCO(t+1))
roll rate     r = sum N(t+1) / sum P3(t)                    over quarters t <= T-1
loss rate     L = sum F_H(t) / sum [S(t) + r x P3(t)]       over quarters t <= T-H
trend         rate = w x (last K = 8 quarters) + (1 - w) x (all quarters),  w = 0.5
caps          r in [0, 1];  L_c in [0, CAP_c(T)]: cap B, the class's industry p90 of
              yearly loss rates known at T, 1 under 3 known years (Dec 2; before: L <= 1)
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
   per-bank error +16%, dollar bias -25% becomes +6%, pooled over
   2003-2024. By regime the L <= 1 bias runs from -7% to -63% (open
   question 2). Dec 2: a per-class cap from industry history beats it in
   every regime at H = 4 ("Loss cap and thin history, Dec 2"). Cap B is
   the default from Dec 2 (Daniel); `CAP = "flat"` restores L <= 1.
4. **Horizon: 4 quarters from 2026-12-02** (Daniel, open question 3). The
   sections before "Loss cap and thin history" used 8 quarters, about how
   long problem loans take to resolve. 4 quarters is more accurate (33 vs
   69 bp) and unbiased in dollars (-7%), but it leaves out losses that come
   in year 2.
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
  2007, 0.6 in 2010. This is the lag at turning points ("By regime":
  predictions made in 2006-08 came out 74% low).
- **Charge-offs per $ of loans in the worst year:** construction 8%,
  consumer 12.5%, 1-4 family 4%, C&I 4%, multifamily 2.6%, farmland 0.8%.
  Multifamily and nonfarm CRE rose again in 2022-24.
- **Banks differ from each other** as much as classes do. Among banks
  with 20+ quarters of history, the middle half has an all-loans L of
  0.23-0.61 and an r of 0.16-0.39. Which is why the bank's own rates win.

## Out-of-sample test, first pass (`oos.txt`, `oos_error.png`, `oos_industry.png`)

Note: the figures here are the Nov 28 run (H = 8, L <= 1). `oos.txt` and
the two PNGs now hold the Dec 3 defaults; see "Defaults rerun, Dec 3".

First pass, pooled over 2003-2024 with ad hoc periods. "By regime" below
replaces it for every conclusion. It is kept for the parameter tests
(trend weight, cap, horizon), which were run only here.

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

## By regime (`regimes.R`, `regimes.txt`, `regimes.png`, `regime_bias.png`, `regime_backtest.png`)

Regimes are set by the quarter of the report (when the prediction is
made). An 8-quarter outcome from late in one regime runs into the next.
Every number has its sample beside it. Bank-quarters overlap (the same
bank, overlapping windows), so they overstate the effective sample. The
AUC ranges resample failed banks; the charge-off errors have no range.

### The regimes, and the data behind the boundaries

All banks summed, by year (`regimes.txt` section 1). Failures =
FAILURE + ASSISTANCE events.

| Regime | Net charge-offs, % of loans | 90+ / nonaccrual, % of loans (Q4) | 30-89, % (Q4) | Failures | 10-year Treasury | What the data say about the boundary |
|---|---|---|---|---|---|---|
| 1984-1991 S&L / early 90s | 0.7 → 1.4 | 2.7-3.8 | not reported | 2,409 (2,012 + 397 assisted), peak 534 in 1989 | 12.5 → 7.9 | Stress is clear. But **1992 still looks like stress** (charge-offs 1.1%, serious 3.0%, 181 failures). The calm starts in 1993-94, so this boundary is a year early and 1992 is a transition year |
| 1992-2006 calm | 0.4-1.1 | 0.7-3.0 | 0.8-1.3 (2001 on) | 301; under 12 a year after 1994 | 7.0 → 4.8 | Calm, with a mild bump in 2001-02 (recession; charge-offs 1.0% in 2002) |
| 2007-2011 GFC | 0.6 → 2.6 → 1.6 | 1.4 → 5.4 → 4.2 | 1.4 → 2.0 → 1.3 | 430 | 4.6 → 2.8 | 2007 is right: serious loans doubled (0.8% → 1.4%) and 30-89 rose (1.0% → 1.4%), while charge-offs barely moved (0.4% → 0.6%) until 2008 (1.4%) |
| 2012-2019 calm, low rates | 1.1 → 0.5 | 3.6 → 0.9 | 1.1 → 0.6 | 118 (51 in 2012, 24 in 2013) | 1.8-2.9 | **2012 is still the GFC tail** (1.1% charge-offs, 3.6% serious, 51 failures). Calm from 2013-14, so a year early again |
| 2020-2021 COVID | 0.5, then 0.3 | 1.2, then 0.9 | 0.6, then 0.5 | 4 | 0.9-1.4 | A recession in which delinquency **fell**: 30-89 reached its lowest since 2001 and charge-offs their lowest since 1984. That is the signature of forbearance and stimulus. The CARES Act let modified loans be reported as current |
| 2022-2026 rising rates | 0.3 → 0.7 (2024) | 0.7 → 1.0 | 0.6 | 14, including UFB | 1.4 → 3.0 → 4.0 → 4.6 | 2022 is right: the 10-year rose 1.5 points, the most in any year of the table. Charge-offs doubled by 2024 while problem loans rose only a little |

The boundaries are kept as Daniel set them, so results compare across
studies. Two of them (1991/92 and 2011/12) put a transition year into
the calm regime that follows. Both calm regimes therefore look slightly
worse than they would with the data's own breaks.

### Out of sample by regime

Two model sets. **With 30-89** (the chosen model) can only be tested from
2003. **Serious-only** (no 30-89, so no roll step: L = charge-offs per $
of serious loans) reaches 1986, using all-loans models only before 1993
(classes start in 1991). Each has a 2-year history requirement.

With 30-89, H = 8 (as-of years; the 2022 regime ends at 2024 Q3, the last
quarter with 8 known quarters):

| Regime (as-of) | Banks | Bank-quarters | Actual charge-offs, bp | Own by class: bias / mean bias bp / MAE / rank corr | Blend by class: MAE | Industry by class: bias / MAE | 90% of nonaccrual: MAE | Lowest error |
|---|---|---|---|---|---|---|---|---|
| 2003-2006 | 9,083 | 129,950 | 131 | -50% / -15 / 49 / 0.50 | 55 | -48% / 60 | 66 | own by class |
| 2007-2011 | 8,176 | 146,575 | 371 | -18% / -31 / 125 / 0.53 | 125 | -8% / 167 | 142 | own by class (tie with blend) |
| 2012-2019 | 6,691 | 179,417 | 106 | -7% / +20 / 53 / 0.49 | 53 | +2% / 71 | 101 | blend (tie) |
| 2020-2021 | 4,745 | 36,940 | 66 | -24% / +1 / 36 / 0.37 | 36 | -13% / 49 | 74 | own by class (tie) |
| 2022-2024 | 4,524 | 47,761 | 126 | **-63%** / -20 / 39 / 0.48 | 38 | -59% / 46 | 61 | blend (tie) |

Same, H = 4 (two more years of 2022+ outcomes):

| Regime (as-of) | Bank-quarters | Actual, bp | Own by class: bias / MAE / rank corr | Industry by class: MAE |
|---|---|---|---|---|
| 2003-2006 | 135,012 | 55 | -13% / 23 / 0.54 | 33 |
| 2007-2011 | 152,613 | 184 | -6% / 59 / 0.63 | 74 |
| 2012-2019 | 187,444 | 55 | +5% / 27 / 0.51 | 36 |
| 2020-2021 | 38,161 | 30 | **+21%** / 17 / 0.37 | 26 |
| 2022-2025 | 66,102 | 59 | **-33%** / 18 / 0.49 | 24 |

Serious-only, H = 8, all-loans models (the only test that reaches the S&L
years):

| Regime (as-of) | Banks | Bank-quarters | Actual, bp | Own: bias / MAE / rank corr | Industry: bias / MAE / rank corr | 90% of nonaccrual: bias / MAE |
|---|---|---|---|---|---|---|
| 1986-1991 | 15,979 | 285,154 | 241 | -22% / 143 / **0.50** | -10% / **141** / 0.43 | -4% / 145 |
| 1992-2006 | 14,874 | 564,889 | 146 | -41% / 72 / 0.48 | -27% / 98 / 0.34 | -44% / 87 |
| 2007-2011 | 8,176 | 146,576 | 371 | -15% / 132 / 0.53 | -8% / 165 / 0.47 | -46% / 142 |
| 2012-2019 | 6,691 | 179,417 | 106 | +3% / 63 / 0.48 | +40% / 103 / 0.40 | -12% / 101 |
| 2020-2021 | 4,745 | 36,940 | 66 | -11% / 44 / 0.37 | +45% / 86 / 0.25 | -7% / 74 |
| 2022-2024 | 4,524 | 47,761 | 126 | -61% / 42 / 0.44 | -46% / 64 / 0.32 | -61% / 61 |

**Who the dollar bias comes from** (own by class, with 30-89, H = 8).
Banks over $10B of loans hold 82-91% of charge-offs in every regime, so
they set the dollar bias. But in 2022-24 the shortfall is in every size
class:

| 2022-2024 | Banks | Bias | Mean bias, bp |
|---|---|---|---|
| Loans over $10B | 128 | -64% | -61 |
| $1-10B | 688 | -52% | -29 |
| Under $1B | 3,896 | -45% | -18 |

In 2012-19, by contrast, small banks are over-predicted (+58%) while large
ones are under-predicted (-11%).

### Where it breaks, and what that means for today

- **GFC: the speed of deterioration.** Predictions made in 2006-08
  (8,419 banks, 93,088 bank-quarters) came out 74% low over 8 quarters
  (48% low over 4). At those dates the problem loans did not yet exist,
  and no ratio of problem loans can see losses on loans still current.
  Once problems showed (2009-11), the estimate caught up. Over the whole
  regime it is -18%.
- **COVID: forbearance.** Problem-loan stocks were held down (record-low
  30-89 in 2021), and so were charge-offs (stimulus). Over 4 quarters the
  model over-predicts (+21%). Over 8 it under-predicts (-24%), because the
  2023 losses arrive. Ranking power is the weakest of any regime
  (correlation 0.37 against 0.48-0.63), because forbearance blurred which
  banks held the problems. The 2020-21 quarters also sit in every bank's
  long-run average (w = 0.5) with artificially low losses.
- **2022-now: the regime that matters, and the worst.** Charge-offs rose
  from 0.3% to 0.7% of loans while problem loans barely moved. Per $ of
  serious loans, 8-quarter charge-offs went from 0.5-0.7 (2020-21) to
  1.4-1.6 (2022-24): consumer and office CRE losses came quickly, without
  long stays in nonaccrual. The loss rate learns only from outcomes at
  least 8 quarters old, so in 2022-24 it was still learning from 2014-16.
  - **Consequence for today:** read a credit hidden loss now as a floor.
    It is about 60% too low in dollars over 8 quarters, and about 33% over
    4. Its ranking of banks (correlation 0.48) is as good as in calm years.
  - The failure backtest cannot settle anything for this regime: 14 failed
    banks, most from rates, runs or fraud, and one (UFB) from credit.
- **1986-91: no better than industry on error, better at ranking.** Bank
  histories were at most 7 years long and 30-89 did not exist. The
  bank's own rate ties industry on error (143 vs 141 bp) but ranks better
  (0.50 vs 0.43).

### Fixes for the lag: tested, none kept

Rules fixed in `regimes.R` before the results were read. Keep a fix only
if, in 2022-now, it lowers the error at both horizons without raising
the absolute dollar bias, and does not lower AUC or raise false flags in
the backtest. And in every other regime it must raise error by at most 5%
and false flags by at most a quarter.

| Fix | What it does | 2022-now (H = 8 / H = 4) | Elsewhere | Verdict |
|---|---|---|---|---|
| A1 recent | Rates from the last 4 known quarters only (w = 1, K = 4) | MAE 38.5 → 38.5 / 17.7 → 17.6; bias -63% → -66% | Small gains in calm years and COVID; nothing at the 2006-08 turn (-74% → -72%) | **No**: no gain where it matters, because the last 4 *known* quarters are still 8 quarters old |
| A2 run-rate floor | EL at least (H ÷ 4) × the last 4 quarters' net charge-offs | MAE 38.5 → 34.5 / 17.7 → 17.3; bias -63% → -34% / -33% → -15%. Backtest AUC 0.701 → 0.711, but false flags 578 → 625 bank-quarters | MAE +17% (2003-06), +11% (GFC), +22% (2012-19), +13% (COVID). False flags 2.6× (2003-06), 1.0% → 1.5% (GFC), 0.27% → 0.40% (2012-19). Turn 2006-08: -74% → -62% | **No**: the only fix that helps today, but it breaks the calm regimes |
| A3 jump trigger | Serious loans doubled in 4 quarters and ≥ 2% of loans → EL at least 50% of them | MAE 38.5 → 39.9 / 17.7 → 20.3 | Fires on 49,651 bank-quarters (7,660 banks) in 2003-26, mostly small banks doubling from a low base. Turn 2006-08: -74% → -74% | **No** |

What this says: the lag is not a tuning problem. At a turning point the
losses come from loans that are still current, which a problem-loan
method cannot see however it weights its history. The run-rate floor
works today only because today's losses are visible as charge-offs
before they show as problem loans (open question 9).

### Failure backtest by regime

Fails within a year after the report is public (FAILURE + ASSISTANCE,
plus UFB). Reports whose year is not over by 2026-11-28 are dropped unless
the bank failed. AUC [90% range from resampling failed banks]. Flag =
equity after hidden losses < 2% of assets.

Credit piece alone (serious-only, so it reaches 1986) vs reported equity:

| Regime | Bank-quarters | Failed banks | Enough? | AUC reported equity | AUC equity after credit hidden loss | Flag catches (banks): equity / credit | False flags (share of healthy bank-quarters): equity / credit |
|---|---|---|---|---|---|---|---|
| 1984-1991 (from 1986) | 347,275 | 1,496 of 2,409 events | yes | 0.939 [0.935-0.944] | **0.954** [0.950-0.958] | 1,111 / 1,320 | 1.1% / 2.9% |
| 1992-2006 | 650,923 | 230 | yes | 0.881 [0.856-0.905] | 0.899 [0.875-0.922] | 119 / 155 | 0.1% / 0.3% |
| 2007-2011 | 162,844 | 482 | yes | 0.911 [0.899-0.921] | **0.941** [0.931-0.950] | 217 / 425 | 0.1% / 1.2% |
| 2012-2019 | 200,215 | 99 | partly | 0.974 [0.958-0.987] | 0.978 [0.962-0.990] | 65 / 85 | 0.1% / 0.4% |
| 2020-2021 | 40,281 | 2 | **no** | 1.000 | 1.000 | 1 / 1 | 0.0% / 0.0% |
| 2022-2026 | 69,715 | 14 | **no** | 0.698 [0.574-0.816] | 0.701 [0.577-0.819] | 3 / 6 | 0.8% / 0.8% |

Rate score today vs rate + credit (2003 on; 2003-06 has only 7 failed
banks):

| Regime | Failed banks | AUC rate | AUC rate + credit | Flag catches | False flags |
|---|---|---|---|---|---|
| 2007-2011 | 420 | 0.914 [0.902-0.925] | **0.943** [0.933-0.953] | 200 → 373 | 0.1% → 1.1% |
| 2012-2019 | 99 | 0.973 [0.957-0.987] | 0.978 [0.961-0.990] | 66 → 83 | 0.1% → 0.3% |
| 2022-2026 | 14 | 0.743 [0.626-0.847] | 0.753 [0.636-0.859] | 8 → 10 | 7.0% → 7.0% |

What the backtest supports:

- The credit piece ranks failures better only in the two regimes with
  hundreds of credit failures (S&L, GFC), where the ranges do not
  overlap.
- In 1992-2006 and 2012-19 the gain is small, within noise.
- It costs more false flags everywhere: 0.1% → 0.3-1.2% of healthy
  bank-quarters, 2.9% in 1986-91.
- In 2022-26 the rate score drives the flags (7% of healthy bank-quarters
  are under 2% after rate losses), and the credit piece adds almost
  nothing in either direction.
- 913 of the 2,409 1984-91 events have no scoreable report in the year
  before failure. Most are probably savings institutions without FDIC
  call reports, but this was not checked.

### What we cannot conclude

- **Anything about failures in 2020-21 (2), 2003-06 (7-9) or 2022-26
  (14).** In 2022-26 the AUC range runs from 0.57 to 0.82 for every
  score, and most of those failures were not credit failures.
- **Whether the method warns earlier in a fast credit shock.** UFB is one
  case, it showed only in the last report, and no variant tested here
  would have moved it earlier.
- **Precision of the error figures.** The bank-quarters overlap, so the
  charge-off errors have no honest confidence range. Differences under a
  few bp (own vs blend) are ties.
- **The roll step before 2001**: no 30-89 data, so the S&L test is
  serious-only.
- **Live use of the regime labels.** They are drawn after the fact; a
  live score never knows which regime it is in. The data also put two of
  the boundaries a year earlier than the calm actually began.
- **Look-ahead from restatements.** The API serves amended figures (spec
  trap 10), here as in the main backtest.

## Loss cap and thin history, Dec 2 (`caps_study.R`, `caps.R`, `caps.txt`)

Daniel's ask (2026-12-02): drop the arbitrary L <= 1 if history supports
something better, stay "as close to historical as possible so we can
defend it", and for thin histories test the industry average as the
prediction. Settings: own rates by class with 30-89, w = 0.5, **H = 4**
(H = 8 once, at the end). The same bank-quarters for every variant
(loans >= $5M, as-of 2003 on). Runtime 177 s (H = 4: 123 s including a
regression rerun; H = 8: 40 s).

### What was tested, each rate written out

Per class c, bank b, as-of quarter T (rates.R and caps.R):

```
own rate        L_b,c(T) = max(0, 0.5 x L_last8 + 0.5 x L_all)    the bank's own (as before)
industry rate   L_ind,c(T) = the same, all banks summed                    (as before)
yearly industry L_c,y = sum F_H(t) / sum [S(t) + r_y x P3(t)],  t in year y, all banks;
                r_y = sum N(t+1) / sum P3(t) over the same quarters      (as calibrate.R)
                known at T once qi(last quarter of y with an outcome) + H <= qi(T)
cap A           1                                                          (until now)
cap B           CAP_c(T) = 90th percentile (R type 7) of the L_c,y known at T;
                1 while fewer than 3 years are known
cap C           none (infinity)
EL_c            min(L, cap) x [S_c(T) + r x P3_c(T)]     the cap applies to own and industry rates alike
thin rule "own"       the bank's own rate whenever it has any history     (until now)
thin rule "industry"  the industry class rate when n_b,c < 20
                      (n = the bank's quarters with this class's problem loans and a known outcome)
```

The yearly rates reproduce `industry_rate_ranges.csv` (H = 8, 2001-2024
p90: consumer 4.08, C&I 1.64, other 1.15, 1-4 family 0.95). Cap B at a few
dates (H = 4):

| Class | 2006 Q4 | 2010 Q4 | 2019 Q4 | 2025 Q4 | H = 8, 2025 Q4 |
|---|---|---|---|---|---|
| Construction | 0.12 | 0.51 | 0.39 | 0.32 | 0.97 |
| Multifamily | 0.09 | 0.35 | 0.29 | 0.26 | 0.77 |
| Nonfarm CRE | 0.12 | 0.31 | 0.24 | 0.25 | 0.64 |
| 1-4 family | 0.15 | 0.46 | 0.34 | 0.27 | 1.01 |
| Farmland | 0.05 | 0.16 | 0.13 | 0.11 | 0.30 |
| C&I | 0.56 | 0.97 | 0.74 | 0.61 | 1.71 |
| Consumer | 1.51 | 1.77 | 1.65 | 1.70 | 4.11 |
| Other | 0.38 | 0.55 | 0.51 | 0.53 | 1.15 |

So cap B is **tighter than 1 for real estate** (0.05-0.5 at H = 4) and
**looser for consumer** (1.5-1.8). Daniel's "cards are typically 1.3 or
1.5" matches the consumer class over 4 quarters (yearly median 1.46); over
8 quarters it is 3.2. The class is cards, auto and other consumer
together, since card-only fields were not pulled. How often the cap binds
on a bank's own rate (H = 4, `caps_binds.csv`): cap 1 cuts 35% of
consumer, 16% of "other" and 11% of C&I bank-quarters, and at most 4% of
any real-estate class. Cap B cuts 9-25% in every class. Without a cap,
the 99th percentile of own rates is 4-13 for C&I, consumer and other.

### By regime, H = 4

Each cell: dollar bias / per-bank MAE (bp of loans) / rank correlation.
"Thin" = bank-quarters whose all-loans history is n < 20 (the z < 1
flag). Cap letter + thin rule: "own" = current rule, "ind" = industry
imputed when the class has n < 20.

**Calm 2003-06.** All: 9,390 banks, 135,012 bank-quarters, actual 55 bp.
Thin: 9,389 banks, 128,268 (n counts only quarters since 2001, when 30-89
starts, so here nearly every bank is "thin").

| Variant | All banks | Thin history |
|---|---|---|
| A own (now) | -13% / 22.8 / 0.54 | -11% / 22.7 / 0.54 |
| B own | **-6% / 21.8 / 0.55** | -4% / 21.7 / 0.55 |
| C own | +126% / 45.7 / 0.54 | +36% / 43.5 / 0.54 |
| A ind | -12% / 32.5 / 0.47 | -9% / 32.9 / 0.48 |
| B ind | 0% / 34.7 / 0.47 | +3% / 35.2 / 0.48 |
| C ind | +12% / 37.6 / 0.47 | +14% / 38.3 / 0.48 |

**Stress 2007-10.** All: 8,485 banks, 124,182 bank-quarters, actual 199 bp.
Thin: 1,564 banks, 15,905.

| Variant | All banks | Thin history |
|---|---|---|
| A own (now) | -13% / 59.2 / 0.63 | -12% / 86.3 / 0.65 |
| B own | **-17% / 54.6 / 0.63** | -29% / 75.2 / 0.64 |
| C own | +95% / 134.1 / 0.63 | +44% / 205.0 / 0.64 |
| A ind | -14% / 56.3 / 0.64 | -28% / 78.2 / 0.65 |
| B ind | -16% / 55.0 / 0.64 | -22% / 78.0 / 0.64 |
| C ind | +2% / 60.2 / 0.64 | -20% / 78.3 / 0.64 |

**2011-19.** All: 7,265 banks, 215,875 bank-quarters, actual 62 bp. Thin:
759 banks, 8,864.

| Variant | All banks | Thin history |
|---|---|---|
| A own (now) | +12% / 30.7 / 0.55 | +79% / 56.1 / 0.58 |
| B own | **+29% / 28.0 / 0.56** | +59% / 46.1 / 0.58 |
| C own | +43% / 48.1 / 0.55 | +169% / 125.3 / 0.57 |
| A ind | +12% / 30.2 / 0.55 | +164% / 51.6 / 0.58 |
| B ind | +30% / 28.8 / 0.56 | +172% / 53.6 / 0.58 |
| C ind | +40% / 34.6 / 0.55 | +172% / 53.6 / 0.58 |

**COVID 2020-21.** All: 4,936 banks, 38,161 bank-quarters, actual 30 bp.
Thin: 68 banks, 438 (too few to read).

| Variant | All banks | Thin history |
|---|---|---|
| A own (now) | +21% / 17.2 / 0.37 | -25% / 140.1 / 0.27 |
| B own | **+49% / 16.4 / 0.37** | -30% / 138.2 / 0.28 |
| C own | +61% / 22.2 / 0.37 | +96% / 241.5 / 0.28 |
| A ind | +21% / 17.3 / 0.37 | -9% / 142.3 / 0.27 |
| B ind | +49% / 16.7 / 0.37 | -4% / 141.4 / 0.28 |
| C ind | +59% / 20.5 / 0.37 | -4% / 141.4 / 0.28 |

**2022 on (as-of 2022-25).** All: 4,638 banks, 66,102 bank-quarters,
actual 59 bp. Thin: 85 banks, 1,018 (too few to read).

| Variant | All banks | Thin history |
|---|---|---|
| A own (now) | -33% / 17.7 / 0.49 | -63% / 73.2 / 0.51 |
| B own | **-16% / 15.9 / 0.50** | -62% / 71.5 / 0.50 |
| C own | 0% / 60.8 / 0.50 | +54% / 82.8 / 0.51 |
| A ind | -33% / 17.7 / 0.49 | -69% / 76.4 / 0.52 |
| B ind | -16% / 16.2 / 0.50 | -64% / 75.9 / 0.52 |
| C ind | -1% / 59.3 / 0.50 | -64% / 75.9 / 0.52 |

**Pooled 2003-25.** All: 9,862 banks, 579,332 bank-quarters, actual 77 bp.
Thin: 9,834 banks, 154,493.

| Variant | All banks | Thin history |
|---|---|---|
| A own (now) | -7% / 32.6 / 0.57 | -10% / 31.8 / 0.55 |
| B own | **+1% / 30.1 / 0.58** | -8% / 29.2 / 0.56 |
| C own | +63% / 65.7 / 0.57 | +40% / 65.6 / 0.55 |
| A ind | -8% / 34.1 / 0.57 | -10% / 39.3 / 0.50 |
| B ind | +3% / 33.6 / 0.57 | 0% / 41.2 / 0.50 |
| C ind | +16% / 42.7 / 0.57 | +10% / 43.8 / 0.50 |

**H = 8 once, for comparison** (own rates, all banks; same cell format):

| Regime (bank-quarters) | A (now) | B | C |
|---|---|---|---|
| Calm 2003-06 (129,950) | -50% / 48.8 / 0.50 | -40% / 47.9 / 0.50 | +63% / 180.6 / 0.49 |
| Stress 2007-10 (119,272) | -31% / 126.7 / 0.54 | +1% / 141.3 / 0.53 | +98% / 525.8 / 0.53 |
| 2011-19 (206,720) | +8% / 61.3 / 0.54 | +64% / 68.9 / 0.55 | +94% / 181.1 / 0.54 |
| COVID 2020-21 (36,940) | -24% / 36.3 / 0.37 | +46% / 37.0 / 0.40 | +83% / 53.6 / 0.39 |
| 2022-24 (47,761) | -63% / 38.5 / 0.48 | -26% / 34.5 / 0.50 | +64% / 493.5 / 0.50 |
| Pooled (540,643) | -25% / 69.0 / 0.53 | +15% / 74.6 / 0.53 | +87% / 275.9 / 0.54 |

### What it shows

- **What the cap protects against (C).** Without a cap the error doubles
  or worse in every regime (pooled 32.6 → 65.7 bp; 2022 on 17.7 → 60.8),
  and dollars run 43-126% high outside 2022 on. A few bank-class rates
  built on tiny denominators reach 4-13. A cap is needed. The value 1 was
  not derived from anything.
- **Cap B at H = 4 has the lowest per-bank error in all five regimes**
  (by 0.8-4.6 bp) and the same or slightly better ranking. Dollar bias
  improves where the model under-predicts (2003-06 -13% → -6%; 2022 on
  -33% → -16%; pooled -7% → +1%). It gets worse where the model already
  over-predicts (2011-19 +12% → +29%, COVID +21% → +49%) and in stress
  (-13% → -17%).
- **At H = 8 cap B is not better**: it wins only in 2003-06 and 2022-24,
  and is worse pooled (69.0 → 74.6 bp). With H = 4 the default, that is
  a note, not a reason.
- **Whether industry imputation helps thin histories depends on the cap.**
  - With cap B, the bank's own rate wins in every regime. Pooled over
    thin histories it is 29.2 bp against 41.2, with rank correlation 0.56
    against 0.50. But 2003-06 makes up 128,268 of the 154,493 pooled
    rows. Over 2007-25 alone (26,225 thin bank-quarters) the gap is
    smaller: 66.2 vs 70.7 bp.
  - With cap A, imputation wins in 2007-10 (78.2 vs 86.3) and 2011-19
    (51.6 vs 56.1). Over 2007-25 it is 70.2 vs 76.5 bp.
  - With no cap (C), imputation wins in every regime (2007-25: 70.9 vs
    173.9). Imputation then works as a cap on wild short-history rates.
  - So imputation stands in for a sensible cap. Once cap B is in place
    it no longer helps, and the bank's own rate, B-capped, is the lowest
    of all six variants on thin histories (66.2 bp over 2007-25). This
    agrees with the blend test (assumption 6).

### Recommendation

Replace L <= 1 with cap B: each class's industry 90th-percentile yearly
loss rate, from years known at the forecast date, at H = 4. It is the
historical rule Daniel asked for, and it has the lowest per-bank error in
every regime (pooled 32.6 → 30.1 bp; dollar bias -7% → +1% pooled and -33%
→ -16% today, but worse in 2007-10, 2011-19 and COVID). Keep some cap: none
doubles the error. With cap B, keep the bank's own rate for thin histories
and only flag them (z < 1): imputing the industry class average is worse
there (2007-25: 70.7 vs 66.2 bp), though it would help under cap A or no
cap. Approved by Daniel (Dec 2) and now the prototype's default.

### Caveats, both ways

- **Against B, single-bank blowups.** Cap B binds a bank to the industry's
  worst-decile year, and one bank can be worse than that. UFB at 2026 Q3
  holds $2,143M of serious multifamily loans: under cap B (multifamily
  0.257 at H = 4) its EL is at most $551M (credit hidden loss about $545M
  after its $6M allowance), against $2.14B under cap 1 and $2.22B of
  actual unshown loss. Equity after rate and credit hidden losses is still
  negative ($390M - $173M - $545M), so UFB would still
  be flagged, but its loss would be about three-quarters understated. The
  Dec 3 rerun of `score.R` confirms it: EL $539M, credit hidden $533M.
- **Against B, over-prediction in calm years.** +29% in 2011-19 and +49% in
  COVID over 4 quarters. That is conservative. In the Dec 3 rerun of the
  failure backtest, flags actually fell ("Defaults rerun, Dec 3").
- **For B, early years understate its tightness, if anything.** Until 3
  years are known (2003-04 at H = 4) it falls back to 1. Its 2006 caps
  come from calm years only (real estate about 0.1), the tightest it ever
  was, right before the GFC, and it still had the lower stress error.
- **For imputation.** "Own beats industry on thin histories" holds only
  under cap B. Under cap A (2007-10, 2011-19) and with no cap (every
  regime), imputation wins. If cap B is rejected, imputation should be
  reconsidered. The B-own vs B-industry gap over 2007-25 (4.5 bp) rests on
  26,225 thin bank-quarters, about 2,000 banks.
- **Regime edges differ from "By regime"** (2007-10 and 2011-19 here,
  as Daniel set them for this test; 2007-11 and 2012-19 there). The A rows
  are therefore not exactly the earlier tables' numbers, except 2003-06
  and 2022 on.
- **Noise.** Windows overlap, so no confidence ranges. Gaps of 1-2 bp
  (B own vs B ind in 2011-19 and COVID) are ties.
- **Thin-history samples are tiny after 2010**: 759 banks (2011-19), 68
  (COVID), 85 (2022 on). In 2003-06 "thin" is nearly every bank, because
  n counts only quarters since 2001.
- **"Consumer" is not cards.** The 1.5-1.7 matches Daniel's card figure,
  but the class also holds auto and other consumer loans.

## Defaults rerun, Dec 3 (`oos.txt`, `score.txt`, `oos_*.png`, `ufb.png`)

`oos.R` and `score.R` rerun with the approved defaults: own rates by
class, H = 4, cap B, thin history flagged only. `oos.R` now crosses
H = 4/8 with w = 0/0.5/1 and cap B/flat (the L <= 2 setting is gone).
The all-loans models (`bank_tot`, `ind_tot`, `blend_tot`) are capped the
same way, with the all-loans industry p90. The L <= 2 figures quoted
earlier come from the Nov 28 run (in git history) and are no longer in
the grid. The default reproduces the cap study's "B own" row exactly (pooled
2003-25: 30.1 bp, bias +1%, 579,332 bank-quarters), and `caps_study.R`
now asserts that `cl_models()` gives both cap A and cap B.

| 2026 Q3 | Before (H = 8, L <= 1) | After (H = 4, cap B) |
|---|---|---|
| UFB expected credit loss | $2,143.8M | $539.0M |
| UFB credit hidden loss | $2,137.5M | $532.6M |
| UFB adjusted equity, combined | -32.47% (percentile 0.0) | -5.34% (percentile 0.1; 6th worst bank) |
| Industry expected credit loss (all banks) | $87.0B | $78.0B |
| Industry credit hidden loss | $6.1B (183 banks; 45 > 1% of assets) | $0.84B (38 banks; 7) |
| Worst-5% list vs rate-only | 3 in, 3 out | 1 in, 1 out |

What changed in the backtest (639,849 bank-quarters and 517 failed banks
now, against 605,694 and 511 at H = 8: the shorter horizon scores more
recent quarters, so the samples differ):

- **AUC falls slightly in the regimes with many failures** (combined:
  all 0.943 → 0.926; 2008-12 0.950 → 0.932) and is unchanged where failures
  are few (2022-26: 0.865 → 0.860, 14 failed banks).
- **Fewer flags, fewer catches.** "Adjusted equity < 2%", combined: 443 →
  341 failed banks caught; false rate 1.2% → 0.9%; precision 14.8% → 10.5%.
- **Failed banks' unshown loss found by the credit piece:** median 0.23 →
  0.01. Over 4 quarters with real-estate rates capped at 0.1-0.5, the
  credit piece finds little of a failing bank's loss. It is a floor, and a
  lower one than at H = 8.
- **UFB is still flagged** (combined adjusted equity negative), but its
  loss is about three-quarters understated ($0.53B credit hidden against
  $2.22B unshown), as the caveat in "Loss cap" predicted.

## Cap × horizon grid, Dec 3 (`grid.R`, `grid.txt`)

Daniel (Dec 3): "Why are we capping on the worst history? Just roll out
a run uncapped." Each change tested on its own: cap flat (L <= 1), cap B
(class p90, out of sample) or none (`CAP = "none"` in `rates.R`), each at
H = 4 and 8. Own rates by class, w = 0.5, same out-of-sample setup as
`oos.R` and `score.R`; the p90/H = 4 row reproduces the defaults rerun
exactly. Defaults unchanged.

| Cap, H | Credit piece finds (median share of failed banks' unshown loss) | Combined AUC | UFB expected credit loss | Per-bank error (bp) / $ bias, all banks | Healthy banks $ bias | Worst regime bias |
|---|---|---|---|---|---|---|
| flat, 4 | 5% | 0.932 | $2,143.5M | 32.6 / -7% | -6% | -33% (2022 on) |
| p90, 4 (default) | 1% | 0.926 | $539M | 30.1 / +1% | +2% | +49% (COVID) |
| none, 4 | 7% | 0.929 | $144,344M | 65.7 / +63% | **+79%** | +126% (2003-06) |
| flat, 8 | 23% | **0.943** | $2,144M | 69.0 / -25% | -25% | -63% (2022 on) |
| p90, 8 | 30% | 0.938 | $1,612M | 74.6 / +15% | +16% | +64% (2011-19) |
| none, 8 | 59% | 0.932 | $163,797M | 275.9 / +87% | **+99%** | +98% (2007-10) |

Samples. Failed-bank share: 562 failed banks (H = 4), 556 (H = 8), FAILURE
2000-2026 with an FDIC loss and a last report within 200 days. AUC: 517
failed banks / 639,849 bank-quarters (H = 4), 511 / 605,694 (H = 8). Error:
579,332 bank-quarters of 9,862 banks (H = 4), 540,643 of 9,536 (H = 8),
2003 on, loans >= $5M; healthy = banks that never failed or got assistance
1997 on (563,593 / 527,164 bank-quarters). UFB's unshown loss is $2,220M
(FDIC loss + reported equity). The bp error is over H quarters of losses, so
it is not comparable between H = 4 and 8.

What it shows:

- **No cap does find more of the failed banks' loss** (59% at H = 8), but
  it does not rank them better: combined AUC 0.932, below flat/H = 8's 0.943.
  Its total hidden loss is more than the unshown loss at 179 of 556 failed
  banks (flat/H = 8: 24).
- **No cap overshoots healthy banks badly**: expected credit loss is 79%
  (H = 4) and 99% (H = 8) more than what they charged off, and 215 bp of
  loans too high per bank-quarter at H = 8. UFB comes out at $144-164B, 24-28×
  its $5.9B of assets. The likely cause, not traced bank by bank: with no
  cap, a bank's own loss rate on a small past base of problem loans has no
  upper bound.
- **The horizon does most of the work on failed banks.** At every cap,
  H = 8 finds 4-37× more of the unshown loss than H = 4 and has the higher
  AUC (on slightly different samples: 511 against 517 failed banks; the
  AUC gaps of 0.005-0.017 have no resampled range here). Flat/H = 8 (the setting before Dec 2) is the best on AUC and puts
  UFB at $2.14B against $2.22B unshown. Its cost is a -25% dollar bias on
  healthy banks (-63% in 2022 on).
- **Cap B at H = 8** is in between: it finds 30% of the failed banks' loss,
  AUC 0.938, UFB $1.61B, healthy banks +16%.

Recommendation (not applied; defaults stay cap B, H = 4 until Daniel
decides). Judged first on failed banks: flat cap L <= 1 at H = 8. It ranks
failing banks best (AUC 0.943) and puts UFB at $2.14B against $2.22B
unshown. Cap B/H = 8 is the runner-up: it finds more of the failed banks'
loss (30% against 23%) and is closer on all banks (+15% against -25%), but
its AUC is lower (0.938) and it puts UFB at $1.61B. Uncapped is not worth it:
it overstates healthy banks' losses by 79-99% and UFB's by 65-74×, and it
ranks failing banks no better. This supersedes the Dec 2 recommendation
(cap B, H = 4) on the failure criterion; that one was judged on all-bank
accuracy.

## Simple roll rates, Dec 3 (`simple.R`, `simple_study.R`, `simple.txt`)

Daniel (Dec 3): "Why not just do roll rates? ... look back at the last
year ... if it's more than their allowance, then just add that to the
allowance. Otherwise, just use the allowance." And: "the more we segment
and the more we get fancy, the more you can overfit." Tested, same
out-of-sample setup and scoring (`simple_study.R check` reproduces
`score.R` for cap B, H = 4 exactly):

- **S1**: total loans only, the bank's own last K = 4, 8, 12, 16 quarters
  with a known outcome, no cap. Roll r = new serious / 30-89 (kept in
  [0, 1]: it is a share), loss L = charge-offs over H / (serious + r ×
  30-89), EL = L × (serious + r × 30-89) today, hidden = max(0, EL −
  allowance). No own history: the industry rate over the same quarters.
- **S2**: the same by class (the 8 classes, summed).
- Fixes for a small denominator: **F0** average of quarterly ratios, **F1**
  ratio of sums, **F2** banks whose serious loans were under 0.5% or 1% of
  loans over their last K quarters take the pooled rate of all such
  bank-quarters. Not asked, added for the cap question: **F1 with L <= 1**.
- **S3**: flag only, quarter-over-quarter change in nonaccrual (or serious)
  loans per $ of last quarter's loans, above the bank's own mean + 2 sd of
  its last 8 quarters, or above the quarter's industry p95 (a high
  percentile rather than the industry average, so the flag is rare).

| Model (K = lookback quarters) | H | Credit piece finds | Combined AUC [90%] | UFB EL | bp / $ bias, all | Healthy bias | Worst regime |
|---|---|---|---|---|---|---|---|
| Grid: cap B, by class (default) | 4 | 1% | 0.926 [0.916-0.936] | $539M | 30.1 / +1% | +2% | +49% COVID |
| Grid: flat L <= 1, by class | 8 | 23% | 0.943 [0.934-0.951] | $2,144M | 69.0 / -25% | -25% | -63% 2022 on |
| Grid: no cap, by class | 8 | 59% | 0.932 [0.924-0.939] | $163,797M | 276 / +87% | +99% | +98% GFC |
| S1, K 4, F1 | 4 | 8% | 0.932 [0.923-0.941] | $6,597M | 57.8 / +17% | +20% | +57% COVID |
| S1, K 4, F0 | 8 | 75% | 0.921 [0.913-0.928] | $9,724M | 648 / +138% | +162% | +289% GFC |
| S1, K 4, F1 | 8 | 56% | 0.934 [0.926-0.941] | $12,805M | 606 / +86% | +103% | +119% 2011-19 |
| S1, K 4, F2 1% | 8 | 56% | 0.935 [0.928-0.942] | $12,805M | 340 / +62% | +70% | +115% GFC |
| S1, K 16, F1 | 8 | 42% | 0.931 [0.923-0.939] | $4,359M | 307 / +198% | +264% | +441% GFC |
| **S1, K 4, F1, L <= 1** | 8 | **30%** | **0.946 [0.938-0.955]** | **$2,177M** | 72.4 / -19% | -18% | -57% 2022 on |
| S1, K 4, F1, L <= 1 | 4 | 7% | 0.935 [0.927-0.944] | $2,177M | 34.2 / -1% | 0% | +42% COVID |
| S2, K 4, F1 | 8 | 76% | 0.928 [0.920-0.936] | $247,634M | 638 / +182% | +208% | +236% 2022 on |
| S2, K 4, F1, L <= 1 | 8 | 23% | 0.946 [0.938-0.954] | $2,143M | 67.9 / -29% | -29% | -66% 2022 on |

Selected rows; all 80 runs (S1/S2 × K 4/8/12/16 × 5 fixes × H 4/8) are in
`simple.txt`. Samples as in the grid: 562 / 556 failed banks for "finds"
(H = 4 / 8), 517 / 511 failed banks and 639,849 / 605,694 bank-quarters for
AUC, 579,333 / 540,644 bank-quarters for the error (2003 on, loans >= $5M;
the grid and S2 rows have one fewer). UFB's unshown loss: $2,220M. The 90%
AUC range resamples failed banks (`auc_boot`).

What it shows:

- **On catching failed banks, the simplest model bounded at L <= 1 ranks
  them best**: S1 with Daniel's one-year lookback at H = 8 has the highest
  AUC of everything tested (0.946 [0.938-0.955], against 0.943 for the
  flat-capped class model; those ranges overlap, so "at least as good"). It
  puts UFB at $2.18B against $2.22B. The cost is a -18% dollar bias on
  healthy banks (-57% in 2022 on).
- **The uncapped models find a bigger share of failed banks' loss (56-76%
  against 30%) only by inflating everyone's**: at H = 8, K = 4, healthy
  banks' losses come out 103% too high and UFB at $12.8B (twice its
  assets), and failing banks rank no better (AUC 0.934 [0.926-0.941]; the
  ranges barely overlap the bounded model's). Longer lookbacks do not fix
  it: healthy +63% (K 8), +123% (K 12), +264% (K 16). Bounded, AUC moves
  little with K (0.946, 0.945, 0.943, 0.942).
- **Segments do not earn their keep**: by class, AUC is the same once
  bounded (0.946) and worse unbounded (0.928). Bounded, its error is only
  slightly lower (68 against 72 bp) and its dollar bias worse (-29% against
  -19%). Unbounded, UFB comes out at $65-1,605B, likely from tiny class
  denominators (not traced class by class).
- **Fixes**: F1 (ratio of sums) is needed. F0 has the lowest AUC at every
  S, K and H (0.912-0.926; one 2009 bank-quarter has EL $6.1B on $24M of
  loans, from a quarter with $0 serious loans). F2 trims the error (606 → 340 bp
  at K 4, H 8) and adds ≤ 0.005 AUC, but does not stop the blow-ups: they
  come from banks whose bad loans grew fast (UFB's serious loans a year
  earlier were 1.35% of today's), and those are not in a low-bad-loan bucket
  today.
- **S3 flags alone are too noisy** (1997 on, 543 failed banks, 816,215
  bank-quarters):

| Flag | Failed banks flagged in last year | Flags that fail within a year | Healthy bank-quarters flagged | Growth as a ranking, AUC |
|---|---|---|---|---|
| nonaccrual growth > own mean + 2 sd | 48% | 0.6% | 7.5% | 0.59 |
| nonaccrual growth > industry p95 | 71% | 1.6% | 4.8% | 0.59 |
| serious growth > own mean + 2 sd | 46% | 0.6% | 7.3% | 0.59 |
| serious growth > industry p95 | 69% | 1.5% | 4.8% | 0.59 |

  The combined score's "adjusted equity < 2%" flag: 10-15% of flags fail,
  0.9-1.2% of healthy bank-quarters flagged ("Defaults rerun"). With 5% of
  healthy quarters flagged, a healthy bank gets about one flag every five
  years, so the median lead (24-25 months from the first flag in the 3
  years before failure) says little.

**Why the loss rate needs a bound.** A dollar of bad loans cannot lose more
than a dollar, so a rate above $1 per $1 only means loans went bad and
were charged off between quarter-ends, and applying it to a bank whose bad
loans have since piled up counts those losses again. Example, UFB at
2026 Q3 (S1, K = 4, H = 4): over its last 4 quarter-ends it held $120M of
serious and rolling 30-89 loans in total, and charged off $363M in the
following year, a rate of $3.03 per $1. On today's $2.18B of problem
loans that predicts $6.6B, more than its $5.9B of assets; bounded at $1 per
$1 it gives $2.18B, against $2.22B actually lost or unshown.

Recommendation (not applied; defaults unchanged). Use Daniel's simplest
model with one fixed bound: total loans, the bank's own last 4 quarters,
ratio of sums, H = 8, loss rate at most $1 per $1 of bad loans, hidden =
max(0, EL − allowance). It ranks failing banks best of everything tested
(AUC 0.946 against 0.943 for the class model and 0.934 uncapped) and sizes
UFB at $2.18B against $2.22B. The uncapped versions find more of failed
banks' loss only because they inflate every bank's loss (healthy banks by
103%), and classes, longer lookbacks, the bucket and nonaccrual growth
alone (5% of healthy bank-quarters flagged, 1.6% of flags fail) do not
beat it. Its weakness is all-bank accuracy: healthy banks' losses come out
18% low (57% low in 2022 on).

## Prototype score and backtest (`score.txt`)

Note: this section and the UFB table below are the first pass (H = 8,
L <= 1). `score.txt` now holds the Dec 3 defaults; see "Defaults rerun".

`adjusted equity = (EQTOT - rate hidden loss - credit hidden loss) / assets`,
using `hidden_loss_history` for the rate piece and the out-of-sample
credit EL above. 605,694 bank-quarters with both pieces, 1997-2026.

First pass, by the backtest's eras (by the year the report went public).
The regime version is in "By regime".

| Era | Failed banks | Enough to conclude? | AUC: reported equity | AUC: rate only (today) | AUC: credit only | AUC: rate + credit | Worst 5% catches, today / combined | Flag < 2%: caught, today / combined | Flag false rate, today / combined |
|---|---|---|---|---|---|---|---|---|---|
| all | 511 | yes, but 442 are 2008-12 | 0.915 | 0.919 | 0.941 | 0.943 | 473 / 478 | 273 / 443 | 0.9% / 1.2% |
| 1997-2007 | 22 | barely | 0.742 | 0.749 | 0.776 | 0.784 | 7 / 12 | 3 / 4 | 0.0% / 0.1% |
| 2008-2012 | 442 | yes | 0.920 | 0.923 | 0.950 | 0.950 | 413 / 416 | 222 / 393 | 0.1% / 1.2% |
| 2013-2021 | 69 | partly | 0.966 | 0.965 | 0.972 | 0.972 | 66 / 66 | 42 / 53 | 0.1% / 0.2% |
| 2022-2026 | 14 | **no** | 0.788 | 0.853 | 0.792 | 0.865 | 10 / 11 | 8 / 10 | 5.5% / 5.5% |

The pooled "all" row is mostly the 2008-12 row, and it should not be
quoted as how the score works today. Flag precision (share of flags that failed within a year): 6.7% today,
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

- **The "allowance far below problem loans" case, confirmed from raw
  2026 Q3** (`pipeline/out/raw/risdate.20260930.parquet`, CERT 29566):
  - Loans `LNLSGR` $3,059.4M. Nonaccrual `NALNLS` $2,159.1M (70.6% of
    loans). 90+ accruing `P9LNLS` $1.7M, 30-89 `P3LNLS` $16.0M.
  - Allowance `LNATRES` $6.3M: 0.29% of nonaccrual. Q3 provision
    `ELNATQ` $319.0M. Q3 net charge-offs `NTLNLSQ` $362.5M. Equity $389.7M.
  - The allowance does not roll forward from Q2: $81.7M + $319.0M −
    $362.5M = $38.3M, against $6.3M reported. Some other change of
    $31.9M, which the fields we hold do not show (a transfer to loans held
    for sale, the allowance for off-balance-sheet exposures, or a later
    amendment would each do it; we cannot tell which).
  - Among the 4,172 banks that quarter with loans, problem-loan and
    allowance figures, only 0.08% of those with
    problem loans had lower coverage. The median bank's allowance is 2.0
    times its problem loans. Of the 99 banks with problem loans above 5%
    of loans, 8 have an allowance below 10% of them.
  - This is the case the measure is built for: the allowance is the only
    thing subtracted from expected loss, so with almost no allowance
    nearly all of the $2.14B counts as hidden.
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

1. **Model choice. Decided (Daniel, 2026-12-02: "go with it").** The
   bank's own rates by class; z < 1 only flags a thin history, and nothing
   is blended. (The question was: keep z < 1 only as a flag, or keep the
   blend, which ties overall and loses on thin histories?) Imputing the
   industry rate for thin histories was then tested ("Loss cap and thin
   history, Dec 2").
2. **The loss-rate cap. Decided: cap B, Daniel Dec 2.** Each class's
   industry 90th-percentile yearly loss rate, from years known at the date,
   with 1 as the fallback under 3 known years (H = 4: real estate 0.1-0.5,
   C&I about 0.6-1.0, consumer 1.5-1.8). It has the lowest error in every
   regime (pooled 32.6 → 30.1 bp, today's bias -33% → -16%). The cost:
   UFB-type blowups are capped hard, and dollar bias gets worse in
   2007-10, 2011-19 and COVID. Thin history keeps the bank's own rate and
   is only flagged; the industry class rate is used only where the bank
   has no history for the class. Now the default (`CL_PARAMS`).
3. **Horizon. Decided (Daniel, 2026-12-02: "go with it"): H = 4 is the
   default.** H = 4 is closer in every regime (2022-25: -33% vs -63% for
   H = 8) but leaves out year-2 losses. `CL_PARAMS` in `rates.R` now says
   H = 4 (code changed Dec 3). The earlier sections report H = 8 as run at the time;
   `regimes.R` pins H = 8 and L <= 1 so that it reproduces.
4. **The lag.** Three simple fixes were tested and none kept ("By
   regime"). A straight-line trend on the bank's serious loans would add
   nothing at a turning point either, because the losses come from loans
   that are still current. Stop here and treat the credit piece as a floor
   at turning points? Or try a market-wide signal (e.g. the industry's
   last-4-quarter charge-off rate vs its long-run average) as the one
   allowed trend?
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
8. **Before 2001.** Done in the second pass: the serious-only variant
   covers 1986-2000. It ranks S&L-era failures better than reported equity
   (AUC 0.954 vs 0.939, 1,496 failed banks), at 2.9% false flags against
   1.1%.
9. **The run-rate floor in today's regime only?** It is the one fix that
   helps in 2022-now (bias -63% → -34%) and the rules reject it because it
   breaks the calm regimes. Switching it on only when the industry's
   charge-offs run above their problem-loan stock would be a regime
   switch. That is exactly what the regime labels cannot do live (they are
   drawn after the fact). Worth testing, or too clever?
10. **An allowance-coverage line. Not needed:** the app already shows it
    (Overview, "Allowance Coverage", with a 1x warning line).
11. **Regime boundaries.** The data put two breaks a year earlier than
    the calm actually began (calm from 1993, not 1992; from 2013, not
    2012). Keep your boundaries (as now, so results compare), or move
    them?

## Files

`research/credit-loss/`:

- `01_pull_classes.R` (one-off pull), `load.R` (panel), `rates.R` (the
  formulas, including the serious-only variant), `labels.R` (failure
  labels, AUC).
- `calibrate.R`, `oos.R`, `score.R`, `regimes.R`, `chart.R`, with their
  `*.txt` summaries and PNGs. Full tables are in `out/` (gitignored).
- `caps.R` (the study's cap and thin-history variants; cap B itself,
  `cl_ind_yearly` and `cl_cap_oos`, is in `rates.R` as the default),
  `caps_study.R` (→ `caps.txt`, `out/caps_*.csv`), and `test_caps.R`
  (offline tests, including the defaults:
  `Rscript research/credit-loss/test_caps.R`).
- `grid.R` (cap × H grid, Dec 3 → `grid.txt`, `out/grid_*.csv`): one
  setting per call (`grid.R flat_H4`, ...), then `grid.R` alone for the
  summary. It runs `score.R` per setting through `CL_EL` / `CL_TAG`.

- `simple.R` (Daniel's simple roll rates and S3 flags, Dec 3),
  `simple_study.R` (→ `simple.txt`, `out/simple_*.csv`; one part per
  call: `check`, `ref`, `S1_H4`, `S1_H8`, `S2_H4`, `S2_H8`, `flags`,
  `example`, then no argument for the summary), `test_simple.R` (offline
  tests).

Order: pull, calibrate, oos, score, regimes, caps_study, grid, simple_study,
chart (about 2, 7, 1, 3, 3, 15, 20 and 1 minutes).
