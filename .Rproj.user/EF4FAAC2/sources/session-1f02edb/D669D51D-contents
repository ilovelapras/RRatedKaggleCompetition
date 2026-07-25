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
- [ ] Add held-out validation (20% of Cases) — to evaluate models and tune ensemble weights
- [ ] Add interaction terms (individual chars × ASCs) after `|`

### Phase 1: Fast Models — Verify Pipeline 🔄 IN PROGRESS
- [x] Conditional Logit — generic formula (`choice ~ vars | 0`)
- [x] Random Forest — baseline ML
- [x] XGBoost — binary classifier with Platt calibration
- [x] LightGBM — binary classifier with Platt calibration
- [ ] Mixed Logit — **DEFERRED** (too slow with 8 random params on 86k rows × 40+ min hangs)
- [ ] Latent Class — **DEFERRED** (test after pipeline works)
- [ ] Verify submission CSV (row count, sum to 1, no NAs)

### Phase 2: Advanced Models (Deferred)
- [ ] Mixed Logit — test with fewer random params (Price, CC, GN only) or use `mlogit::mlogit` with `rpar` + low draws
- [ ] Latent Class Logit — 2–4 classes, test runtime first
- [ ] Add interaction terms (individual chars × ASCs) in formulas

### Phase 3: ML Tuning
- [ ] XGBoost — hyperparameter tuning via CV
- [ ] LightGBM — hyperparameter tuning via CV
- [ ] Probability calibration — compare isotonic vs Platt scaling via CV log loss

### Phase 3: ML Models (Review & Tune)
- [ ] XGBoost — hyperparameter tuning via CV
- [ ] LightGBM — hyperparameter tuning via CV
- [ ] Probability calibration — test isotonic vs Platt scaling via CV log loss

### Phase 4: Ensemble & Submission
- [ ] Optimize ensemble weights via grid search on CV log loss
- [ ] Retrain all models on full training data with best-found configs
- [ ] Verify: probabilities sum to 1, no missing values, CSV matches sample
- [ ] Generate final `submission.csv`
- [ ] Submit to Kaggle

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
- [ ] Probabilities sum to 1 per row (No, Ch1-Ch4)
- [ ] No missing values
- [ ] CSV format matching sample_submission2024.csv
- [ ] File named appropriately for Kaggle upload
