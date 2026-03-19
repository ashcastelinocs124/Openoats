FROM python:3.11-slim

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

# Zoom SDK libraries should be mounted at /app/zoom-sdk/
# See README for download and setup instructions

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080"]
