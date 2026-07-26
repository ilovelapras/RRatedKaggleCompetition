options(warn = -1)
suppressPackageStartupMessages({
  library(data.table)
  library(mlogit)
  library(gmnl)
  library(randomForest)
  library(xgboost)
  library(lightgbm)
  library(caret)
  library(pROC)
  library(mltools)
  library(Matrix)
})

set.seed(42)

setDTthreads(4)

read_data <- function() {
  train <- fread("train2024.csv")
  test <- fread("test2024.csv")
  sample_sub <- fread("sample_submission2024.csv")
  list(train = train, test = test, sample_sub = sample_sub)
}

reshape_long <- function(dt, is_train = TRUE) {
  id_vars <- c("Case", "No", "Task")
  alt_specific <- grep("^(CC|GN|NS|BU|FA|LD|BZ|FC|FP|RP|PP|KA|SC|TS|NV|MA|LB|AF|HU|Price)[0-9]$", names(dt), value = TRUE)
  alt_features <- unique(gsub("[0-9]$", "", alt_specific))
  ind_vars <- setdiff(names(dt), c(id_vars, alt_specific, "Ch1", "Ch2", "Ch3", "Ch4"))
  
  long_rows <- vector("list", 4)
  
  for (alt in 1:4) {
    cols <- c(id_vars, ind_vars)
    alt_cols <- paste0(alt_features, alt)
    cols <- c(cols, alt_cols)
    if (is_train) cols <- c(cols, paste0("Ch", alt))
    
    sub <- dt[, ..cols]
    setnames(sub, alt_cols, alt_features)
    sub[, alt := alt]
    if (is_train) {
      choice_col <- paste0("Ch", alt)
      sub[, choice := get(choice_col)]
      sub[, (choice_col) := NULL]
    }
    long_rows[[alt]] <- sub
  }
  
  long <- rbindlist(long_rows)
  setorder(long, Case, Task, alt)
  
  if (is_train) {
    long[, choice := as.factor(choice)]
  }
  
  long
}

prepare_mlogit_data <- function(long_dt, choice_var = "choice", shape = "long", add_id = FALSE) {
  dt <- copy(long_dt)
  dt[, chid := paste(Case, Task, sep = "_")]
  if (is.null(choice_var)) choice_var <- "choice"
  if (!choice_var %in% names(dt)) {
    dt[, (choice_var) := 0L]
    dt[dt[, .I[1], by = chid]$V1, (choice_var) := 1L]
  }
  if (is.factor(dt[[choice_var]])) {
    dt[, (choice_var) := as.integer(as.character(get(choice_var)))]
  }
  args <- list(choice = choice_var, shape = shape, alt.var = "alt",
               chid.var = "chid")
  if (add_id) args$id.var <- "Case"
  do.call(mlogit.data, c(list(data = dt), args))
}

cv_folds_by_case <- function(dt, n_folds = 5, seed = 42) {
  set.seed(seed)
  cases <- unique(dt$Case)
  folds <- sample(rep(1:n_folds, length.out = length(cases)))
  names(folds) <- cases
  dt[, fold := folds[as.character(Case)]]
  dt
}

conditional_logit <- function(train_long, test_long) {
  train_mlogit <- prepare_mlogit_data(train_long)
  test_mlogit <- prepare_mlogit_data(test_long, choice_var = NULL)
  
  alt_features <- grep("^(CC|GN|NS|BU|FA|LD|BZ|FC|FP|RP|PP|KA|SC|TS|NV|MA|LB|AF|HU|Price)$", 
                       names(train_long), value = TRUE)
  
  formula_str <- paste("choice ~", paste(alt_features, collapse = " + "), "| incomea")
  formula <- as.formula(formula_str)
  
  model <- suppressWarnings(suppressMessages(mlogit(formula, data = train_mlogit, reflevel = "4")))

  pred <- predict(model, newdata = test_mlogit)
  test_choices <- test_long[, .I[1], by = .(Case, Task)]
  pred_dt <- data.table(Case = test_choices$Case, Task = test_choices$Task, pred)
  setnames(pred_dt, c("Case", "Task", "Ch1", "Ch2", "Ch3", "Ch4"))

  pred_dt
}

random_forest_model <- function(train_long, test_long) {
  features <- grep("^(CC|GN|NS|BU|FA|LD|BZ|FC|FP|RP|PP|KA|SC|TS|NV|MA|LB|AF|HU|Price|segment|year|miles|night|ppark|gender|age|educ|region|Urb|income)$", 
                   names(train_long), value = TRUE)
  
  train_rf <- train_long[, c(features, "choice"), with = FALSE]
  test_rf <- test_long[, features, with = FALSE]
  
  rf <- randomForest(choice ~ ., data = train_rf, ntree = 200, 
                     probability = TRUE, nodesize = 20)
  
  pred_prob <- predict(rf, test_rf, type = "prob")
  prob_chosen <- pred_prob[, "1"]
  
  test_idx <- test_long[, .I[1], by = .(Case, Task)]$V1
  test_choices <- test_long[test_idx, .(Case, Task)]
  
  pred_matrix <- matrix(prob_chosen, ncol = 4, byrow = TRUE)
  pred_dt <- data.table(Case = test_choices$Case, Task = test_choices$Task,
                        Ch1 = pred_matrix[,1], Ch2 = pred_matrix[,2],
                        Ch3 = pred_matrix[,3], Ch4 = pred_matrix[,4])
  
  row_sums <- rowSums(pred_dt[, .(Ch1, Ch2, Ch3, Ch4)])
  pred_dt[, `:=`(Ch1 = Ch1 / row_sums, Ch2 = Ch2 / row_sums,
                 Ch3 = Ch3 / row_sums, Ch4 = Ch4 / row_sums)]
  
  pred_dt
}

mixed_logit <- function(train_long, test_long) {
  train_mlogit <- prepare_mlogit_data(train_long, add_id = TRUE)
  test_mlogit <- prepare_mlogit_data(test_long, choice_var = NULL, add_id = TRUE)
  
  alt_features <- grep("^(CC|GN|NS|BU|FA|LD|BZ|FC|FP|RP|PP|KA|SC|TS|NV|MA|LB|AF|HU|Price)$", 
                       names(train_long), value = TRUE)
  rand_vars <- c("Price", "CC", "GN")
  rand_vars <- intersect(rand_vars, alt_features)
  
  formula_str <- paste("choice ~", paste(alt_features, collapse = " + "), "| 0")
  formula <- as.formula(formula_str)
  
  model <- gmnl(formula, data = train_mlogit, model = "mixl",
                ranp = setNames(rep("n", length(rand_vars)), rand_vars),
                R = 100, panel = TRUE, correlation = FALSE, print.level = 0)
  
  test_idx <- test_long[, .I[1], by = .(Case, Task)]$V1
  test_choices <- test_long[test_idx, .(Case, Task, alt)]
  setorder(test_choices, Case, Task, alt)
  
  pred <- predict(model, newdata = test_mlogit)
  
  pred_dt <- data.table(Case = test_choices$Case, Task = test_choices$Task, 
                        alt = test_choices$alt, prob = as.vector(pred))
  
  pred_wide <- dcast(pred_dt, Case + Task ~ alt, value.var = "prob", fill = 0)
  setnames(pred_wide, c("1", "2", "3", "4"), c("Ch1", "Ch2", "Ch3", "Ch4"))
  
  pred_wide
}

latent_class_logit <- function(train_long, test_long, n_classes = 2) {
  train_mlogit <- prepare_mlogit_data(train_long, add_id = TRUE)
  test_mlogit <- prepare_mlogit_data(test_long, choice_var = NULL, add_id = TRUE)
  
  alt_features <- grep("^(CC|GN|NS|BU|FA|LD|BZ|FC|FP|RP|PP|KA|SC|TS|NV|MA|LB|AF|HU|Price)$", 
                       names(train_long), value = TRUE)
  
  formula_str <- paste("choice ~", paste(alt_features, collapse = " + "), "| 0 | 0 | 0 | incomea")
  formula <- as.formula(formula_str)
  
  model <- gmnl(formula, data = train_mlogit, model = "lc", Q = n_classes,
                panel = TRUE, print.level = 0)
  
  coefs <- coef(model)
  beta1 <- coefs[grep("^class\\.1\\.", names(coefs))]
  beta2 <- coefs[grep("^class\\.2\\.", names(coefs))]
  class2_intercept <- coefs["(class)2"]
  class2_incomea <- coefs["incomea:class2"]
  
  test_idx <- test_long[, .I[1], by = .(Case, Task)]$V1
  test_choices <- test_long[test_idx, .(Case, Task, alt)]
  setorder(test_choices, Case, Task, alt)
  
  test_long_cases <- copy(test_long)
  test_long_cases[, chid := paste(Case, Task, sep = "_")]
  
  n_test <- nrow(test_long_cases) / 4
  full_pred <- matrix(0, nrow = n_test, ncol = 4)
  
  for (i in 1:n_test) {
    idx <- (i - 1) * 4 + 1:4
    case_data <- test_long_cases[idx, ]
    incomea_val <- case_data$incomea[1]
    
    class2_util <- class2_intercept + class2_incomea * incomea_val
    pi2 <- exp(class2_util) / (1 + exp(class2_util))
    pi1 <- 1 - pi2
    
    x_mat <- as.matrix(case_data[, ..alt_features])
    u1 <- as.vector(x_mat %*% beta1)
    u2 <- as.vector(x_mat %*% beta2)
    p1 <- exp(u1) / sum(exp(u1))
    p2 <- exp(u2) / sum(exp(u2))
    
    full_pred[i, ] <- pi1 * p1 + pi2 * p2
  }
  
  pred_dt <- data.table(Case = test_choices$Case[seq(1, nrow(test_choices), 4)],
                        Task = test_choices$Task[seq(1, nrow(test_choices), 4)],
                        Ch1 = full_pred[, 1], Ch2 = full_pred[, 2],
                        Ch3 = full_pred[, 3], Ch4 = full_pred[, 4])
  
  pred_dt
}

xgboost_model <- function(train_long, test_long, n_folds = 5) {
  features <- grep("^(CC|GN|NS|BU|FA|LD|BZ|FC|FP|RP|PP|KA|SC|TS|NV|MA|LB|AF|HU|Price|segment|year|miles|night|ppark|gender|age|educ|region|Urb|income)$", 
                   names(train_long), value = TRUE)
  
  train_x <- as.matrix(train_long[, lapply(.SD, as.numeric), .SDcols = features])
  train_y <- as.numeric(as.character(train_long$choice))
  test_x <- as.matrix(test_long[, lapply(.SD, as.numeric), .SDcols = features])
  
  train_long[, fold_id := fold]
  
  n_test <- nrow(test_long) / 4
  cv_preds <- matrix(0, nrow = nrow(train_long), ncol = 1)
  test_preds <- matrix(0, nrow = n_test, ncol = 4)
  
  for (fold in 1:n_folds) {
    train_idx <- which(train_long$fold_id != fold)
    val_idx <- which(train_long$fold_id == fold)
    
    dtrain <- xgb.DMatrix(data = train_x[train_idx, ], label = train_y[train_idx])
    dval <- xgb.DMatrix(data = train_x[val_idx, ], label = train_y[val_idx])
    dtest <- xgb.DMatrix(data = test_x)
    
    params <- list(
      objective = "binary:logistic",
      eta = 0.05,
      max_depth = 6,
      subsample = 0.8,
      colsample_bytree = 0.8,
      min_child_weight = 3,
      eval_metric = "logloss",
      nthread = 4,
      seed = 42
    )
    
    watchlist <- list(train = dtrain, eval = dval)
    model <- xgb.train(params, dtrain, nrounds = 500, watchlist, 
                       early_stopping_rounds = 30, verbose = 0)
    
    cv_preds[val_idx, ] <- predict(model, dval)
    test_raw <- predict(model, dtest)
    test_preds <- test_preds + matrix(test_raw, ncol = 4, byrow = TRUE) / n_folds
  }
  
  test_idx <- test_long[, .I[1], by = .(Case, Task)]$V1
  test_choices <- test_long[test_idx, .(Case, Task)]
  
  pred_dt <- data.table(Case = test_choices$Case, Task = test_choices$Task,
                        Ch1 = test_preds[,1], Ch2 = test_preds[,2],
                        Ch3 = test_preds[,3], Ch4 = test_preds[,4])
  
  row_sums <- rowSums(pred_dt[, .(Ch1, Ch2, Ch3, Ch4)])
  pred_dt[, `:=`(Ch1 = Ch1 / row_sums, Ch2 = Ch2 / row_sums,
                 Ch3 = Ch3 / row_sums, Ch4 = Ch4 / row_sums)]
  
  list(pred = pred_dt, cv_preds = cv_preds)
}

lightgbm_model <- function(train_long, test_long, n_folds = 5) {
  features <- grep("^(CC|GN|NS|BU|FA|LD|BZ|FC|FP|RP|PP|KA|SC|TS|NV|MA|LB|AF|HU|Price|segment|year|miles|night|ppark|gender|age|educ|region|Urb|income)$", 
                   names(train_long), value = TRUE)
  
  train_x <- as.matrix(train_long[, lapply(.SD, as.numeric), .SDcols = features])
  train_y <- as.numeric(as.character(train_long$choice))
  test_x <- as.matrix(test_long[, lapply(.SD, as.numeric), .SDcols = features])
  
  train_long[, fold_id := fold]
  
  n_test <- nrow(test_long) / 4
  cv_preds <- matrix(0, nrow = nrow(train_long), ncol = 1)
  test_preds <- matrix(0, nrow = n_test, ncol = 4)
  
  for (fold in 1:n_folds) {
    train_idx <- which(train_long$fold_id != fold)
    val_idx <- which(train_long$fold_id == fold)
    
    dtrain <- lgb.Dataset(data = train_x[train_idx, ], label = train_y[train_idx])
    dval <- lgb.Dataset(data = train_x[val_idx, ], label = train_y[val_idx])
    
    params <- list(
      objective = "binary",
      learning_rate = 0.05,
      num_leaves = 63,
      feature_fraction = 0.8,
      bagging_fraction = 0.8,
      bagging_freq = 5,
      min_data_in_leaf = 20,
      metric = "binary_logloss",
      nthread = 4,
      seed = 42,
      verbose = -1
    )
    
    model <- lgb.train(params, dtrain, nrounds = 500, 
                       valids = list(val = dval),
                       early_stopping_rounds = 30, verbose = 0)
    
    cv_preds[val_idx, ] <- predict(model, train_x[val_idx, ])
    test_raw <- predict(model, test_x)
    test_preds <- test_preds + matrix(test_raw, ncol = 4, byrow = TRUE) / n_folds
  }
  
  test_idx <- test_long[, .I[1], by = .(Case, Task)]$V1
  test_choices <- test_long[test_idx, .(Case, Task)]
  
  pred_dt <- data.table(Case = test_choices$Case, Task = test_choices$Task,
                        Ch1 = test_preds[,1], Ch2 = test_preds[,2],
                        Ch3 = test_preds[,3], Ch4 = test_preds[,4])
  
  row_sums <- rowSums(pred_dt[, .(Ch1, Ch2, Ch3, Ch4)])
  pred_dt[, `:=`(Ch1 = Ch1 / row_sums, Ch2 = Ch2 / row_sums,
                 Ch3 = Ch3 / row_sums, Ch4 = Ch4 / row_sums)]
  
  list(pred = pred_dt, cv_preds = cv_preds)
}

calibrate_probabilities <- function(binary_cv, train_y) {
  n <- length(binary_cv) / 4
  cv_probs <- matrix(binary_cv, ncol = 4, byrow = TRUE)
  row_sums <- rowSums(cv_probs)
  cv_probs <- cv_probs / row_sums
  train_choices <- matrix(train_y, ncol = 4, byrow = TRUE)
  
  cal_models <- vector("list", 4)
  for (j in 1:4) {
    cal_df <- data.frame(y = train_choices[, j], p = cv_probs[, j])
    cal_models[[j]] <- glm(y ~ p, data = cal_df, family = binomial())
  }
  cal_models
}

calibrate_test <- function(cal_models, test_preds) {
  calibrated <- matrix(0, nrow = nrow(test_preds), ncol = 4)
  for (j in 1:4) {
    calibrated[, j] <- predict(cal_models[[j]], newdata = data.frame(p = test_preds[[paste0("Ch", j)]]), type = "response")
  }
  row_sums <- rowSums(calibrated)
  calibrated <- calibrated / row_sums
  calibrated
}

ensemble_predictions <- function(pred_list, weights = NULL) {
  if (is.null(weights)) {
    weights <- rep(1 / length(pred_list), length(pred_list))
  }
  
  ensemble <- pred_list[[1]][, .(Case, Task)]
  
  for (col in c("Ch1", "Ch2", "Ch3", "Ch4")) {
    ensemble[, (col) := Reduce(`+`, Map(function(p, w) p[[col]] * w, pred_list, weights))]
  }
  
  row_sums <- rowSums(ensemble[, .(Ch1, Ch2, Ch3, Ch4)])
  ensemble[, `:=`(Ch1 = Ch1 / row_sums, Ch2 = Ch2 / row_sums, 
                  Ch3 = Ch3 / row_sums, Ch4 = Ch4 / row_sums)]
  
  ensemble
}

log_loss <- function(y_true, y_pred) {
  eps <- 1e-15
  y_pred <- pmax(pmin(y_pred, 1 - eps), eps)
  -mean(log(y_pred[cbind(1:nrow(y_true), y_true + 1)]))
}

create_submission <- function(pred_dt, sample_sub, test_wide, output_file = "submission.csv") {
  no_map <- test_wide[, .(Case, Task, No)]
  pred_dt <- merge(pred_dt, no_map, by = c("Case", "Task"), sort = FALSE)
  setorder(pred_dt, No)
  
  stopifnot(nrow(pred_dt) == nrow(sample_sub))
  stopifnot(all(abs(rowSums(pred_dt[, .(Ch1, Ch2, Ch3, Ch4)]) - 1) < 1e-10))
  
  submission <- copy(sample_sub)
  submission[, c("Ch1", "Ch2", "Ch3", "Ch4") := pred_dt[, .(Ch1, Ch2, Ch3, Ch4)]]
  
  fwrite(submission, output_file)
  cat("Submission saved to:", output_file, "\n")
  cat("Row sums check:", range(rowSums(submission[, .(Ch1, Ch2, Ch3, Ch4)])), "\n")
}

main <- function() {
  cat("Loading data...\n")
  data <- read_data()
  train <- data$train
  test <- data$test
  sample_sub <- data$sample_sub
  
  cat("Reshaping to long format...\n")
  train_long <- reshape_long(train, is_train = TRUE)
  test_long <- reshape_long(test, is_train = FALSE)
  
  cat("Creating CV folds by Case...\n")
  train_long <- cv_folds_by_case(train_long, n_folds = 5)
  
  cat("Running Phase 1: Conditional Logit...\n")
  cl_pred <- conditional_logit(train_long, test_long)
  
  cat("Running Phase 1: Random Forest...\n")
  rf_pred <- random_forest_model(train_long, test_long)
  
  cat("Skipping Mixed Logit (too slow — >15 min)\n")
  ml_pred <- cl_pred
  
  cat("Running Phase 2: Latent Class Logit...\n")
  lc_pred <- tryCatch({
    latent_class_logit(train_long, test_long, n_classes = 2)
  }, error = function(e) {
    cat("Latent Class Logit failed:", e$message, "\n")
    cl_pred
  })
  
  cat("Running Phase 3: XGBoost...\n")
  xgb_result <- xgboost_model(train_long, test_long, n_folds = 5)
  xgb_pred <- xgb_result$pred
  
  cat("Running Phase 3: LightGBM...\n")
  lgb_result <- lightgbm_model(train_long, test_long, n_folds = 5)
  lgb_pred <- lgb_result$pred
  
  cat("Calibrating probabilities...\n")
  train_y <- as.numeric(as.character(train_long$choice))
  xgb_cal_models <- calibrate_probabilities(xgb_result$cv_preds, train_y)
  xgb_cal <- calibrate_test(xgb_cal_models, xgb_pred)
  
  lgb_cal_models <- calibrate_probabilities(lgb_result$cv_preds, train_y)
  lgb_cal <- calibrate_test(lgb_cal_models, lgb_pred)
  
  xgb_cal_pred <- xgb_pred
  xgb_cal_pred[, c("Ch1", "Ch2", "Ch3", "Ch4") := as.data.table(xgb_cal)]
  
  lgb_cal_pred <- lgb_pred
  lgb_cal_pred[, c("Ch1", "Ch2", "Ch3", "Ch4") := as.data.table(lgb_cal)]
  
  cat("Creating ensemble...\n")
  pred_list <- list(cl_pred, rf_pred, xgb_cal_pred, lgb_cal_pred, lc_pred)
  weights <- rep(1/5, 5)
  
  ensemble_pred <- ensemble_predictions(pred_list, weights)
  
  cat("Creating submission...\n")
  create_submission(ensemble_pred, sample_sub, test, "submission.csv")
  
  cat("Done!\n")
}

main()
