# Dev deployment on GCP — `mercurial-feat-519310-t1` (status: PARTIAL)

Date: 2026-12-30/31. Region `europe-west1`; BigQuery datasets in multi-region `EU`. Budget 100 EUR (billing account currency).

## Created (measured)
- Terraform apply of the `platform` config, dev only: 121 resources, 0 destroyed.
- Four images on Cloud Build (`bip` Artifact Registry repo, tag `bootstrap`); Cloud Run jobs `ingest-amazon-dev`, `ingest-obf-dev`, `synthetic-gen-dev`, `dbt-build-dev`.
- Deviations: default compute service account got `storage.objectViewer` (build bucket), `artifactregistry.writer` (`bip`), `logging.logWriter` outside Terraform. First apply failed partway (budget API needed a quota project; images missing); re-planned and re-applied. 4 jobs were untainted and updated with gcloud; jobs are now pointed at rebuilt images with `gcloud run jobs update` (Terraform image tag unchanged).

## Pipeline run
| Step | Result |
|---|---|
| ingest-amazon-dev (All_Beauty) | OK (`ingest-amazon-dev-2x4nr`) |
| ingest-obf-dev | OK (`ingest-obf-dev-7gdrr`) |
| synthetic-gen-dev | NOT RUN (reads `silver_amazon_item`, which dbt has not built) |
| dbt-build-dev | NOT RUN (see blockers) |

Bronze row counts (measured, table metadata): `amazon_reviews` 701,528 rows / 348 MB; `amazon_meta` 112,590 / 163 MB; `obf_products` 3,635 / 25 MB. Silver, gold and mart_bi: 0 (not built). dbt tests on BigQuery: not run. Bytes billed and cost: not measured yet.

## Code bugs fixed in `ingestion/` (found only on GCP; local DuckDB tests not re-run, pytest/duckdb unavailable here)
1. `LoadJobConfig(expiration_timestamp=...)` is invalid; removed.
2. `CREATE SCHEMA` needs `datasets.create`, which the job SA lacks; now created only if `get_dataset` raises NotFound.
3. Location defaulted to `europe-west1`; datasets are `EU`. Now `BQ_LOCATION`, default `EU` (also `synthetic_gen/cloud_job.py`, `dbt/profiles.yml`).
4. Bronze data tables were never created on BigQuery; now created before load.
5. `NOT EXISTS ... IS NOT DISTINCT FROM` rejected by BigQuery; rewritten as NULL-safe equalities.

## Blockers for the dbt step (design differences, need Data Architect / analyst)
- `dbt/models/sources.yml` reads dataset `bronze` and `private`; Terraform creates `bronze_amazon|obf|synthetic_<env>`.
- Models write to `silver`, `gold`, `snapshots`; Terraform creates `silver_amazon|obf|synthetic_<env>` and `gold_core_<env>`.
- `private.reviewer_salt` (needed by `silver_amazon_review`) is not provisioned, and no salt secret has been written.
- The synthetic generator depends on `silver_amazon_item`, so the daily workflow order (generator parallel to ingestion) cannot work on a first run.
- BigQuery SQL for the dbt models has never run.
