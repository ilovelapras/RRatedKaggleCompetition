# The Analytics Edge Competition 2026 - Project Documentation

## Competition Rules
- **Platform**: Kaggle (private competition)
- **Dates**: 24 Jul 2026 12:00 SGT → 1 Aug 2026 12:00 SGT (competition)
- **Report Due**: 10 Aug 2026 12:00 SGT
- **Submissions**: 2/day per team
- **Language**: R only (any package allowed)
- **Team**: One Kaggle account per team, named "representative team N"

## Data Structure
- **Train**: 21,565 rows = 1,135 cases × 19 tasks (wide format, 4 alts per row)
- **Test**: 4,997 rows = 263 cases × 19 tasks (wide format, 4 alts per row)
- **Targets**: Ch1, Ch2, Ch3, Ch4 (binary, exactly one = 1 per row)
- **Alt 4**: Opt-out (all 20 features = 0), chosen ~30.2%
- **Features**: 20 alternative-specific (CC1..HU1–CC4..HU4, Price1–Price4) + 23 individual characteristics (constant within Case)

## Evaluation
- **Metric**: Multi-class Log Loss = -1/n Σᵢ Σⱼ yᵢⱼ log(pᵢⱼ)
- **Benchmark**: 1.38629 (uniform 0.25 each)
- **Leaderboard**: 70% public / 30% private (random split, different yearly)
- **Final Ranking**: Based on private leaderboard; best public submission auto-selected

## Grading
- 7 marks: Private leaderboard (≥3 if beat benchmark)
- 8 marks: Public leaderboard (≥4 if beat benchmark)
- 15 marks: Report (model description, public/private comparison, insights, quality)

## Modeling Strategy

### Phase 0: Bug Fixes ✅ DONE
- [x] Fix `create_submission` call — missing `test_wide` argument in `main()`
- [x] Fix model formulas — changed to generic (`choice ~ vars | 0`) across all models
- [x] Fix mixed logit — moved random parameters before `|` so `ranp` takes effect

---

## Iterative Improvement Plan (2 submissions/day)

### Day 1 — Baseline & Fixes

**Attempt 1 — Pipeline verification:** ✅ SUBMITTED — Score: **1.296** (LB)
- Buggy version: wrong formulas (`choice ~ 0 | vars`), 6-slot ensemble with CL duplicated 3x, broken mixed logit ranp. Score 1.296 = baseline.
- [x] Conditional Logit — generic formula (`choice ~ vars | 0`)
- [x] Random Forest — baseline ML
- [x] XGBoost — binary classifier with Platt calibration
- [x] LightGBM — binary classifier with Platt calibration
- [x] Verify submission CSV (row count, sum to 1, no NAs)
- [ ] Mixed Logit — **DEFERRED** (too slow with 8 random params; still slow with 3 params R=100)
- [x] Latent Class (Q=2) — **IMPLEMENTED** (manual prediction, gmnl has no predict method)

**Attempt 2 — Fix weights + incomea:** ✅ SUBMITTED — Score: **1.257** (LB)
- Fix: CL formula changed from `choice ~ vars | 0` to `choice ~ vars | incomea`
- Fix: Ensemble reduced from 6 to 4 models, weights equalized to `c(0.25, 0.25, 0.25, 0.25)`
- Tag: `v1.257-day1-attempt2`

### Day 2 — Advanced Models

**Attempt 1 — Latent Class + ML skip:** ✅ SUBMITTED — Score: **1.253** (LB)
- CL: `choice ~ vars | incomea` (unchanged)
- Latent Class (Q=2) added to ensemble: `| 0 | 0 | 0 | incomea` formula, manual prediction
- Mixed Logit tried with 3 random params (Price, CC, GN), R=100 — skipped (>15 min)
- Ensemble: expanded from 4 to 5 models (CL, RF, XGB, LGBM, LC), uniform `rep(1/5, 5)`
- Tag: `v1.253-day2-attempt1`

**Attempt 2 — CV weight grid search:**
- [ ] Grid search ensemble weights (step 0.1, 0→1) on CV log loss for CL, RF, XGB, LGBM
- [ ] Use optimal weights

**Attempt 3 — XGBoost tuning:**
- [ ] Grid: eta∈{0.01,0.05,0.1}, max_depth∈{4,6,8}, subsample∈{0.7,0.8,1.0}, min_child_weight∈{1,3,5}
- [ ] Select best via CV log loss

### Day 3 — Model Structure & Calibration

**Attempt 1 — XGBoost multiclass:**
- [ ] Try `multi:softprob` objective on wide-format data (4-class, not binary)

**Attempt 2 — Calibration comparison:**
- [ ] Compare isotonic regression vs Platt scaling via CV log loss
- [ ] Test on XGB and LGBM predictions

### Day 4 — Advanced Models (if time)

**Attempt 1 — Mixed Logit with 3 random params:**
- [ ] Use `mlogit::mlogit` + `rpar` with Price, CC, GN, R=100 draws
- [ ] Skip if runtime > 15 min

**Attempt 2 — Mixed Logit (alt spec) or final ensemble:**
- [ ] If ML works: add to ensemble
- [ ] Or: retrain all with best configs on full data for final submission

---

## Mixed Logit & Latent Class (Deferred)
- Mixed Logit — test with fewer random params (Price, CC, GN only) via `mlogit::rpar` + low draws
- Latent Class Logit — 2–4 classes, test runtime first
- Both skipped during fast pipeline, revisit if time permits

## Version Tracking (Git Tags)
All attempts are committed to `main` and bookmarked with tags for reproducibility.

**Workflow:**
```
git checkout main          # start from latest
# edit Test_1.R → run → submit to Kaggle
git commit -am "Day N Attempt M: description"
git tag v{score}-day{N}-attempt{M}
```

**Tags created so far:**
| Tag | Score | Changes |
|---|---|---|
| `v1.296-day1-attempt1` | 1.296 | Baseline pipeline: buggy formulas, CL×3 ensemble |
| `v1.257-day1-attempt2` | 1.257 | Fix weights to 0.25, add incomea to CL formula |
| `v1.253-day2-attempt1` | 1.253 | Add Latent Class (Q=2) to ensemble, skip Mixed Logit (slow) |

**To view or restore any version:** `git tag` lists all; `git checkout v1.257-day1-attempt2` reproduces it.

## File Structure
```
TAE_project/
├── CLAUDE.md                 # This file
├── setup.R                   # Package installation script
├── Test_1.R                  # Main submission script (to be refactored)
├── train2024.csv             # Training data
├── test2024.csv              # Test data
├── sample_submission2024.csv # Submission template
├── debug_alt.R               # Debug: reshape + mlogit formula testing
├── debug_alt2.R              # Debug: reshape + mlogit formula testing
├── debug_lc.R                # Debug: latent class gmnl
├── debug_lc2.R               # Debug: latent class predictions
└── 3686406.pdf              # Competition rules PDF
```

## Key Technical Notes
- **Reshape**: Wide (1 row = 1 task × 4 alts) → Long (1 row = 1 alternative) for `mlogit`/`gmnl`
- **Validation**: Group by Case, NOT by row (prevents data leakage)
- **Alt 4**: All features zero → identified by ASC only
- **Formula syntax**: In `mlogit`/`gmnl`, vars before `|` = generic coefficients; vars after `|` = ASC interactions. `ranp` only applies to vars before `|`.
- **Interactions**: Individual chars (segment, age, income, ...) × alternative-specific constants — placed after `|`
- **Calibration**: Critical for log loss; Platt scaling via `glm(y ~ p, family=binomial)` is default

## Submission Checklist
- [x] Probabilities sum to 1 per row (No, Ch1-Ch4)
- [x] No missing values
- [x] CSV format matching sample_submission2024.csv
- [x] File named appropriately for Kaggle upload
