# Cloud Run Job image synthetic-gen (image name = job name prefix in infra/terraform/modules/platform). Build with Cloud Build
# from the repo root. Non-root, no secrets baked in; auth = job service account (sa-generator).
FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1
WORKDIR /app
COPY requirements-gcp.txt .
RUN pip install --no-cache-dir -r requirements-gcp.txt
COPY ingestion/__init__.py ./ingestion/__init__.py
COPY ingestion/common ./ingestion/common
COPY synthetic_gen ./synthetic_gen
USER 65532
ENTRYPOINT ["python", "-m", "synthetic_gen.cloud_job"]
