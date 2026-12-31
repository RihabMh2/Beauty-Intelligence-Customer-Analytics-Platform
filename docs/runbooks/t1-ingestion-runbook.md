# Runbook — T1 ingestion, generator, dbt (local verified; GCP steps are NOT executed)

## Run locally (DuckDB)
```
python -m venv .venv && .venv/bin/pip install -r requirements.txt
VENV=.venv scripts/run_local.sh /tmp/bip-local        # ingest All_Beauty + OBF, generate, dbt build, barcode check
.venv/bin/python -m pytest                               # unit + mini end-to-end
```
Peak memory: OBF full load ≈ 2 GB RSS (DuckDB `memory_limit=2GB`, spills to disk); dbt-duckdb threads=2.

## Jobs (Cloud Run Job entrypoints, parameters by flag or env)
| Job | Command | Cadence |
| --- | --- | --- |
| Amazon | `python -m ingestion.amazon.job --category All_Beauty\|Beauty_and_Personal_Care --landing gs://<env>-bip-landing --target bigquery:<project>.bronze` | once (or on new dataset version) |
| OBF delta | `python -m ingestion.obf.job --mode delta ...` | daily |
| OBF full | `python -m ingestion.obf.job --mode full ...` | weekly (needed for deletions) |
| Salt | `BIP_REVIEWER_SALT` (Secret Manager → env) `python -m ingestion.common.salt --target bigquery:<project>.private` | after rotation |
| Generator | `python -m synthetic_gen.generate --products <silver items parquet> --out <dir> --seed 42` then BigQuery Parquet load into `bronze.syn_<table>` | on demand |
| dbt | `dbt build` (target bigquery, `maximum_bytes_billed` guard 50 GiB default) | daily after ingestion |

## Idempotency / replay / backfill
* Ledger key = (source_system, file name, Last-Modified). Re-running a job is a no-op for loaded file versions.
* A crashed load is safe to re-run: the load first deletes rows of that exact file version, all within one transaction.
* OBF: rows inserted only if `(code, last_modified_t)` is new; silver keeps the latest version per code.
* Replay a day: bronze is append-only and `landing/<source>/ingest_date=YYYY-MM-DD/` is immutable → delete the ledger row
  for the file version (and its bronze rows by `_source_file` + `_source_last_modified`) then re-run the job, then `dbt build`.
* Full rebuild of silver/gold from bronze: `dbt build --full-refresh` (snapshots keep history; do not drop them casually).
* Invalid JSON lines go to `bronze._quarantine`; dbt fails if > 0.1% of a file.
* Rollback: BigQuery time travel (7 d) for gold tables; image tag + git tag for code. Not rehearsed on GCP yet.

## Known limitations (see task report)
BigQuery sink, `private.reviewer_salt` BigQuery path, Parquet→BigQuery load for generator output, GCS landing upload and
Dockerfiles are written but untested. Amazon licence unspecified (R1); ODbL attribution required for OBF-derived outputs (R2).
