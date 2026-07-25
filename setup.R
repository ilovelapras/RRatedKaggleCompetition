# Setup script - run once to install all required packages
# Run: source("setup.R")

packages <- c(
  "data.table",   # Fast data manipulation
  "mlogit",       # Conditional/multinomial logit models
  "gmnl",         # Mixed logit, latent class logit
  "randomForest", # Random Forest baseline
  "xgboost",      # XGBoost gradient boosting
  "lightgbm",     # LightGBM gradient boosting
  "caret",        # Model calibration, CV utilities
  "pROC",         # ROC/AUC metrics
  "mltools",      # ML utilities
  "Matrix"        # Sparse matrices
)

# Install missing packages
new_packages <- packages[!(packages %in% installed.packages()[, "Package"])]
if (length(new_packages) > 0) {
  install.packages(new_packages, repos = "https://cloud.r-project.org")
}

# Verify all loaded
invisible(lapply(packages, library, character.only = TRUE))

cat("All packages installed and loaded.\n")