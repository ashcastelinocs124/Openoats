from fastapi import FastAPI
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    zoom_sdk_key: str = ""
    zoom_sdk_secret: str = ""
    bot_name: str = "OpenOats Notetaker"
    host: str = "0.0.0.0"
    port: int = 8080

    class Config:
        env_file = ".env"


settings = Settings()
app = FastAPI(title="OpenOats Bot Server")


@app.get("/health")
async def health():
    return {"status": "ok"}
