# Cloud Run Job image dbt-build (image name = job name prefix in infra/terraform/modules/platform). Build with Cloud Build
# from the repo root (see README "Running on GCP"). Non-root, no secrets baked in; auth = job service account (sa-dbt).
FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 DBT_TARGET=bigquery DBT_PROFILES_DIR=/app/dbt
WORKDIR /app
RUN pip install --no-cache-dir dbt-bigquery
COPY dbt ./dbt
COPY dbt_build ./dbt_build
# dbt writes target/ and logs/ at runtime
RUN mkdir -p dbt/target dbt/logs && chown -R 65532:65532 /app/dbt
USER 65532
ENTRYPOINT ["python", "-m", "dbt_build.job"]
