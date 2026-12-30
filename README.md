# Beauty Intelligence & Customer Analytics Platform

GCP data platform for beauty and retail analytics. See the pull request for the full project.

## Running on GCP

**DuckDB vs BigQuery.** DuckDB is the *local test engine only* (pytest, `scripts/run_local.sh`, dbt target `duckdb`); it needs no
cloud access. Production/dev on GCP uses BigQuery: ingestion writes through `BigQuerySink` (`ingestion/common/sinks.py`,
target `bigquery:<project>.<dataset>`) and dbt runs with `--target bigquery` (`dbt/profiles.yml`).

**Where things are defined** (Terraform, `infra/terraform/modules/`):

| What | Where |
|---|---|
| Cloud Run Jobs (`ingest-amazon-<env>`, `ingest-obf-<env>`, `synthetic-gen-<env>`, `dbt-build-<env>`) | `run_jobs` (`google_cloud_run_v2_job`), instantiated in `platform/main.tf` |
| Cloud Workflows `daily` + Cloud Scheduler trigger (05:00 Europe/Paris) | `orchestration` (`daily.yaml`) |
| Datasets, landing bucket, service accounts, Artifact Registry | `bigquery`, `storage`, `service_accounts`, `artifact_registry` |

**Job images** (repo root is the build context; image name = job name without the `-<env>` suffix):

| Image | Dockerfile | Entrypoint |
|---|---|---|
| `ingest-amazon` / `ingest-obf` | `ingestion/<src>/Dockerfile` | `python -m ingestion.<src>.job` |
| `synthetic-gen` | `synthetic_gen/Dockerfile` | `python -m synthetic_gen.cloud_job` |
| `dbt-build` | `dbt_build/Dockerfile` | `python -m dbt_build.job` → `dbt build --target bigquery` |

Entrypoints read what Terraform sets on the job (`GCP_PROJECT`, `LANDING_BUCKET`, `DATASET_SUFFIX`, `BQ_MAX_BYTES_BILLED`, volume vars
`CUSTOMERS/ORDERS/STORES`): landing = `gs://$LANDING_BUCKET`, bronze target = `bigquery:$GCP_PROJECT.bronze_<source>$DATASET_SUFFIX`
(`ingestion/common/runtime.py`). Explicit `LANDING_ROOT` / `BRONZE_TARGET` still override. `dbt-build` has `max_retries = 1`.

**Build images** (Cloud Build; no local Docker needed). Placeholders: `PROJECT`, `REGION`, `REPO` = Artifact Registry repo, `TAG`:

```bash
for spec in ingest-amazon:ingestion/amazon ingest-obf:ingestion/obf synthetic-gen:synthetic_gen dbt-build:dbt_build; do
  img=${spec%%:*}; dir=${spec#*:}
  gcloud builds submit --project PROJECT --region REGION --config /dev/stdin . <<CFG
steps: [{name: gcr.io/cloud-builders/docker, args: [build, -f, $dir/Dockerfile, -t, REGION-docker.pkg.dev/PROJECT/REPO/$img:TAG, .]}]
images: [REGION-docker.pkg.dev/PROJECT/REPO/$img:TAG]
CFG
done
```

Then set Terraform `image_repository` / `image_tag` to match and apply (apply and builds are manual, approved steps).

**How a run flows.** Scheduler → Workflow `daily` → in parallel `ingest-obf` (OBF → GCS landing → `bronze_obf_<env>`) and
`synthetic-gen` (reads `silver_amazon_<env>.silver_amazon_item`, writes Parquet to the landing bucket and `bronze_synthetic_<env>`)
→ `dbt-build` (silver → gold → `mart_bi_<env>` for Power BI). `ingest-amazon` is a static-snapshot job run on demand
(`gcloud run jobs execute ingest-amazon-<env>`), not part of the daily workflow. Every job reruns safely (ledger on file sha256).

**Known gaps (not verified on GCP; no cloud actions were run):** (1) `dbt/models/sources.yml` points at dataset `bronze` while Terraform
creates `bronze_<source>_<env>`; sources/schemas need the suffix wiring before the first `dbt build --target bigquery`.
(2) `synthetic_gen/cloud_job.py` and the images were not executed against GCP; docker/hadolint are not installed here.
