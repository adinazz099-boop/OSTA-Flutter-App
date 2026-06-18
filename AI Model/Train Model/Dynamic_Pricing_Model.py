import pandas as pd
import numpy as np
import joblib
import matplotlib.pyplot as plt

from sklearn.model_selection import train_test_split, cross_val_score, KFold
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score
from sklearn.dummy import DummyRegressor
from sklearn.ensemble import RandomForestRegressor
from sklearn.linear_model import LinearRegression
from sklearn.utils import shuffle

from xgboost import XGBRegressor


# =========================================================
# 1) Read Excel File
# =========================================================
file_path = "Osta Simulated Dataset.xlsx"   
df = pd.read_excel(file_path)

print("=" * 60)
print("Dataset loaded successfully.")
print("Shape before cleaning:", df.shape)


# =========================================================
# 2) Remove Duplicates
# =========================================================
duplicates_count = df.duplicated().sum()
print("Duplicate rows:", duplicates_count)

df = df.drop_duplicates()

print("Shape after removing duplicates:", df.shape)


# =========================================================
# 3) Clean Text Columns
# =========================================================
text_cols = ["service_type", "time_of_request", "area_level", "distance"]

for col in text_cols:
    df[col] = df[col].astype(str).str.strip()

print("Text columns cleaned.")


# =========================================================
# 4) Define Features and Target
# =========================================================
X = df.drop("final_price_egp", axis=1)
y = df["final_price_egp"]

print("Features and target separated.")
print("X shape:", X.shape)
print("y shape:", y.shape)


# =========================================================
# 5) One-Hot Encoding
# =========================================================
X_encoded = pd.get_dummies(X)

print("Encoding completed.")
print("Encoded X shape:", X_encoded.shape)


# =========================================================
# 6) Train / Test Split
# =========================================================
X_train, X_test, y_train, y_test = train_test_split(
    X_encoded,
    y,
    test_size=0.2,
    random_state=42
)

print("Train/Test split completed.")
print("X_train shape:", X_train.shape)
print("X_test shape:", X_test.shape)


# =========================================================
# 7) Train / Validation Split
# =========================================================
X_train_final, X_val, y_train_final, y_val = train_test_split(
    X_train,
    y_train,
    test_size=0.2,
    random_state=42
)

print("Train/Validation split completed.")
print("X_train_final shape:", X_train_final.shape)
print("X_val shape:", X_val.shape)


# =========================================================
# 8) Build XGBoost Model
# =========================================================
xgb_model = XGBRegressor(
    n_estimators=500,
    max_depth=5,
    learning_rate=0.1,
    random_state=42,
    eval_metric="rmse",
    early_stopping_rounds=20
)

print("XGBoost model created successfully.")


# =========================================================
# 9) Train Model with Validation Monitoring
# =========================================================
print("\n" + "=" * 60)
print("Training started...\n")

xgb_model.fit(
    X_train_final,
    y_train_final,
    eval_set=[(X_train_final, y_train_final), (X_val, y_val)],
    verbose=True
)

print("\nTraining completed.")
print("Best iteration:", xgb_model.best_iteration)
print("Best validation score (RMSE):", xgb_model.best_score)


# =========================================================
# Helper Function for Evaluation
# =========================================================
def evaluate_model(y_true, y_pred, model_name):
    mae = mean_absolute_error(y_true, y_pred)
    rmse = np.sqrt(mean_squared_error(y_true, y_pred))
    r2 = r2_score(y_true, y_pred)

    print(f"\n{model_name}")
    print("MAE:", round(mae, 2))
    print("RMSE:", round(rmse, 2))
    print("R2:", round(r2, 4))

    return mae, rmse, r2


# =========================================================
# 10) Predictions
# =========================================================
train_pred = xgb_model.predict(X_train)
test_pred = xgb_model.predict(X_test)


# =========================================================
# 11) Evaluate Train and Test Performance
# =========================================================
print("\n" + "=" * 60)
print("OVERFITTING CHECK")

train_mae, train_rmse, train_r2 = evaluate_model(y_train, train_pred, "TRAIN RESULTS")
test_mae, test_rmse, test_r2 = evaluate_model(y_test, test_pred, "TEST RESULTS")


# =========================================================
# 12) Baseline Test
# =========================================================
print("\n" + "=" * 60)
print("BASELINE TEST")

baseline_model = DummyRegressor(strategy="mean")
baseline_model.fit(X_train, y_train)

baseline_pred = baseline_model.predict(X_test)
baseline_mae, baseline_rmse, baseline_r2 = evaluate_model(
    y_test, baseline_pred, "BASELINE RESULTS"
)


# =========================================================
# 13) Model Comparison
# =========================================================
print("\n" + "=" * 60)
print("MODEL COMPARISON")

rf_model = RandomForestRegressor(
    n_estimators=200,
    random_state=42
)

lr_model = LinearRegression()

# نستخدم best_iteration تقريبًا بدل 500
best_n_estimators = xgb_model.best_iteration if xgb_model.best_iteration is not None else 148
if best_n_estimators <= 0:
    best_n_estimators = 148

xgb_compare_model = XGBRegressor(
    n_estimators=best_n_estimators,
    max_depth=5,
    learning_rate=0.1,
    random_state=42
)

xgb_compare_model.fit(X_train, y_train)
rf_model.fit(X_train, y_train)
lr_model.fit(X_train, y_train)

xgb_pred = xgb_compare_model.predict(X_test)
rf_pred = rf_model.predict(X_test)
lr_pred = lr_model.predict(X_test)

xgb_metrics = evaluate_model(y_test, xgb_pred, "XGBoost")
rf_metrics = evaluate_model(y_test, rf_pred, "Random Forest")
lr_metrics = evaluate_model(y_test, lr_pred, "Linear Regression")


# =========================================================
# 14) Cross Validation
# =========================================================
print("\n" + "=" * 60)
print("CROSS VALIDATION")

kf = KFold(n_splits=5, shuffle=True, random_state=42)

xgb_cv_model = XGBRegressor(
    n_estimators=best_n_estimators,
    max_depth=5,
    learning_rate=0.1,
    random_state=42
)

r2_scores = cross_val_score(
    xgb_cv_model,
    X_encoded,
    y,
    cv=kf,
    scoring='r2'
)

mae_scores = cross_val_score(
    xgb_cv_model,
    X_encoded,
    y,
    cv=kf,
    scoring='neg_mean_absolute_error'
)

mae_scores = -mae_scores

print("R2 scores for each fold:", r2_scores)
print("Mean R2:", round(r2_scores.mean(), 4))
print("Std R2:", round(r2_scores.std(), 4))

print("MAE scores for each fold:", mae_scores)
print("Mean MAE:", round(mae_scores.mean(), 2))
print("Std MAE:", round(mae_scores.std(), 2))


# =========================================================
# 15) Leakage Test
# =========================================================
print("\n" + "=" * 60)
print("LEAKAGE TEST")

y_shuffled = shuffle(y, random_state=42)

X_train_s, X_test_s, y_train_s, y_test_s = train_test_split(
    X_encoded,
    y_shuffled,
    test_size=0.2,
    random_state=42
)

leak_test_model = XGBRegressor(
    n_estimators=best_n_estimators,
    max_depth=5,
    learning_rate=0.1,
    random_state=42
)

leak_test_model.fit(X_train_s, y_train_s)
y_pred_s = leak_test_model.predict(X_test_s)

leak_mae, leak_rmse, leak_r2 = evaluate_model(
    y_test_s, y_pred_s, "SHUFFLED TARGET RESULTS"
)


# =========================================================
# 16) Residual Analysis
# =========================================================
print("\n" + "=" * 60)
print("RESIDUAL ANALYSIS")

residuals = y_test - xgb_pred
mean_residual = residuals.mean()

print("Mean Residual:", round(mean_residual, 4))

plt.figure(figsize=(10, 6))
plt.scatter(xgb_pred, residuals, alpha=0.7)
plt.axhline(y=0, color='red', linestyle='--')
plt.xlabel("Predicted Price")
plt.ylabel("Residuals")
plt.title("Residual Analysis")
plt.grid(True)
plt.show()

plt.figure(figsize=(10, 6))
plt.hist(residuals, bins=30)
plt.title("Distribution of Residuals")
plt.xlabel("Residual")
plt.ylabel("Count")
plt.grid(True)
plt.show()


# =========================================================
# 17) Training Curves
# =========================================================
print("\n" + "=" * 60)
print("TRAINING CURVES")

results = xgb_model.evals_result()
train_rmse_curve = results['validation_0']['rmse']
val_rmse_curve = results['validation_1']['rmse']

plt.figure(figsize=(10, 6))
plt.plot(train_rmse_curve, label='Train RMSE')
plt.plot(val_rmse_curve, label='Validation RMSE')
plt.xlabel('Boosting Rounds')
plt.ylabel('RMSE')
plt.title('XGBoost Training vs Validation RMSE')
plt.legend()
plt.grid(True)
plt.show()


# =========================================================
# 18) Save Final Model and Columns
# =========================================================
joblib.dump(xgb_compare_model, "price_model.pkl")
joblib.dump(X_encoded.columns.tolist(), "model_columns.pkl")

print("\n" + "=" * 60)
print("FINAL FILES SAVED SUCCESSFULLY")
print("Model saved as: price_model.pkl")
print("Columns saved as: model_columns.pkl")


# =========================================================
# 19) Final Summary
# =========================================================
print("\n" + "=" * 60)
print("FINAL SUMMARY")
print("=" * 60)

print("\nBest XGBoost Test Results:")
print("MAE:", round(xgb_metrics[0], 2))
print("RMSE:", round(xgb_metrics[1], 2))
print("R2:", round(xgb_metrics[2], 4))

print("\nBaseline Results:")
print("MAE:", round(baseline_mae, 2))
print("RMSE:", round(baseline_rmse, 2))
print("R2:", round(baseline_r2, 4))

print("\nCross Validation:")
print("Mean R2:", round(r2_scores.mean(), 4))
print("Std R2:", round(r2_scores.std(), 4))
print("Mean MAE:", round(mae_scores.mean(), 2))
print("Std MAE:", round(mae_scores.std(), 2))

print("\nLeakage Test:")
print("Shuffled MAE:", round(leak_mae, 2))
print("Shuffled RMSE:", round(leak_rmse, 2))
print("Shuffled R2:", round(leak_r2, 4))

print("\nMean Residual:", round(mean_residual, 4))
print("=" * 60)
print("Process completed successfully.")