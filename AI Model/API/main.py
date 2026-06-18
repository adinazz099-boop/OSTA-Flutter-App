from fastapi import FastAPI
from pydantic import BaseModel
import pandas as pd
import joblib
import os
import uvicorn

app = FastAPI(title="AI Pricing API")

model = joblib.load("price_model.pkl")
model_columns = joblib.load("model_columns.pkl")

class PriceRequest(BaseModel):
    service_type: str
    time_of_request: str
    area_level: str
    distance: str
    duration_hours: float

@app.get("/")
def home():
    return {"message": "AI Pricing API Running"}

@app.post("/predict")
def predict(data: PriceRequest):
    input_data = pd.DataFrame([{
        "service_type": data.service_type,
        "time_of_request": data.time_of_request,
        "area_level": data.area_level,
        "distance": data.distance,
        "duration_hours": data.duration_hours
    }])

    input_data = pd.get_dummies(input_data)
    input_data = input_data.reindex(columns=model_columns, fill_value=0)

    prediction = model.predict(input_data)[0]

    return {"predicted_price": round(float(prediction), 2)}

if __name__ == "__main__":
    port = int(os.environ.get("PORT", 8000))
    uvicorn.run(app, host="0.0.0.0", port=port)