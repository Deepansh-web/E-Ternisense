from fastapi import FastAPI

app = FastAPI(title="E-TourneySense API")


@app.get("/health")
def health() -> dict:
    return {"status": "ok"}
