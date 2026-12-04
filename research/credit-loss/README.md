# Credit losses not yet recognized (research)

A data study: can the call report estimate the credit losses a bank has
not booked yet, and would adding them to the hidden-loss score have
flagged failed banks earlier? Method, assumptions, results and open
questions: [`docs/specs/credit-loss.md`](../../docs/specs/credit-loss.md).
Nothing here feeds a mart or the app.

Run from the repo root, after downloading the raw quarters and the
hidden-loss history (`gh release download data-raw --dir pipeline/out/raw`,
`gh release download data-marts --dir pipeline/out/marts --pattern 'hidden_loss_history.parquet'`):

```sh
Rscript research/credit-loss/01_pull_classes.R   # one-off FDIC pull of the class fields, ~17 min, resumable
Rscript research/credit-loss/calibrate.R         # rates by class and period -> calibrate.txt
Rscript research/credit-loss/oos.R               # out-of-sample model test   -> oos.txt
Rscript research/credit-loss/score.R             # prototype score, UFB, backtest -> score.txt
Rscript research/credit-loss/regimes.R           # everything by rate/credit regime -> regimes.txt
Rscript research/credit-loss/caps_study.R        # loss-rate cap and thin history -> caps.txt
Rscript research/credit-loss/grid.R flat_H4      # cap x H grid, one setting per call (flat/p90/none x H4/H8)
Rscript research/credit-loss/grid.R              # then the summary -> grid.txt
Rscript research/credit-loss/simple_study.R check  # simple roll rates: check, ref, S1_H4, S1_H8, S2_H4, S2_H8,
Rscript research/credit-loss/simple_study.R        #   flags, example (one per call), then the summary -> simple.txt
Rscript research/credit-loss/test_simple.R       # offline tests of simple.R
Rscript research/credit-loss/chart.R             # the PNGs
Rscript research/credit-loss/test_caps.R         # offline tests of the cap and the defaults
```

`rates.R` holds every formula and the defaults (`CL_PARAMS`: own rates by
class, H = 4, cap B = each class's industry p90 loss rate; Daniel, Dec 2).
`caps.R` holds the variants the cap study compares, and `load.R` builds
the bank-quarter panel.
Full tables go to `out/` (gitignored).

Charts:

- `class_chargeoffs.png`: next-8-quarter charge-offs by loan class, 1984-2024.
- `class_loss_rate.png`, `class_roll_rate.png`: the two rates by class, 2001-2024.
- `oos_industry.png`: predicted vs actual charge-offs.
- `oos_error.png`: error by model and period.
- `ufb.png`: United Fidelity Bank.
- `regimes.png`: the six regimes and the indicators behind their
  boundaries.
- `regime_bias.png`: dollar bias by regime.
- `regime_backtest.png`: failure AUC by regime, with failed-bank counts.
