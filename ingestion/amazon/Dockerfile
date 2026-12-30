# Cloud Run Job image (built by CI in T2; not built here). Non-root, no secrets baked in.
FROM python:3.12-slim
WORKDIR /app
COPY requirements-gcp.txt .
RUN pip install --no-cache-dir -r requirements-gcp.txt duckdb==2.0.1
COPY ingestion ./ingestion
USER 65532
ENTRYPOINT ["python", "-m", "ingestion.amazon.job"]
