# ADR 05 — dbt dataset wiring on BigQuery (dev), reviewer salt, run order

Status: **accepted** (RIH-16, Data Architect) · Scope: **dev only** (`mercurial-feat-519310-t1`, datasets in `EU`) · Unblocks: RIH-14

Constraints: no destroys, no keys, 100 EUR budget, prod follows the same pattern later with suffix `_prod`.

## Problem (found on the first dev run, RIH-14)

| dbt expects | Terraform created (dev) |
| --- | --- |
| source `bronze` (one dataset, all raw tables) | `bronze_amazon_dev`, `bronze_obf_dev`, `bronze_synthetic_dev` |
| source `private.reviewer_salt` | nothing (secret `reviewer-hash-salt-dev` exists, **no version**, no dataset) |
| models → `silver`, `gold`, `snapshots`, seeds → `silver` | `silver_amazon_dev`, `silver_obf_dev`, `silver_synthetic_dev`, `gold_core_dev`, `mart_bi_dev` (no snapshots dataset) |
| profile `location: europe-west1` | datasets are in multi-region `EU` → every dbt job would fail with "dataset not found in location" |
| — | `_ingest_ledger` / `_quarantine` exist **per bronze dataset**; the synthetic ledger has a different schema (no `rows_quarantined`, `load_kind`, …) |
| synthetic-gen reads `silver_amazon_dev.silver_amazon_item` | the Workflow runs it in parallel with ingestion, **before** dbt has built that table |

## Decision 1 — map in dbt, do not rename datasets

| Option | For | Against |
| --- | --- | --- |
| A. Terraform renames datasets to `bronze`/`silver`/`gold` | no dbt change | dataset rename = destroy + recreate (bronze data lost, reload cost); loses `_dev`/`_prod` isolation in the single shared project; breaks IAM-per-domain design |
| **B. dbt maps layer+domain → Terraform dataset names (chosen)** | no destroy; keeps per-domain IAM and env suffix; DuckDB local run unchanged | one macro + sources.yml change, model `source()` calls updated |

Mapping (BigQuery target only; DuckDB keeps `bronze`/`silver`/`gold`/`snapshots`/`private` so local tests stay green):

| dbt object | BigQuery dataset |
| --- | --- |
| source tables `amazon_reviews`, `amazon_meta` | `bronze_amazon<sfx>` |
| source tables `obf_products`, `obf_full_codes` | `bronze_obf<sfx>` |
| source tables `syn_*` | `bronze_synthetic<sfx>` |
| `_ingest_ledger`, `_quarantine` | one source per bronze dataset, unioned in a new model `silver_ingest_ledger` (in `silver_obf<sfx>`; synthetic columns missing → typed NULL / 0). `mart_data_reliability`, `assert_quarantine_below_threshold`, `assert_volume_vs_previous_load` read that model instead of `source('bronze','_ingest_ledger')` |
| models `silver_amazon_*`, seed `brand_synonyms` | `silver_amazon<sfx>` |
| models `silver_obf_*` | `silver_obf<sfx>` |
| models `silver_syn_*` | `silver_synthetic<sfx>` |
| gold models | `gold_core<sfx>` |
| mart_bi models | `mart_bi<sfx>` (unchanged) |
| snapshots `snap_obf_product` | `silver_obf<sfx>` |
| snapshots `snap_store`, `snap_promotion`, `snap_product_price` | `silver_synthetic<sfx>` |
| source `private.reviewer_salt` | `private<sfx>` (Decision 2) |

Rules: the mapping lives in one place (`dbt/macros/schema.sql` + a `bip_dataset(layer, domain)` helper used by `sources.yml`); a silver model whose name matches no domain prefix must **fail compilation**, not fall back to a default. Snapshots go into the silver dataset of their domain (history of silver; sa-dbt already has dataEditor there) — no new snapshots dataset. `profiles.yml` location becomes `{{ env_var('BQ_LOCATION', 'EU') }}` (Terraform already sets `BQ_LOCATION`).

## Decision 2 — reviewer salt

| Option | Against / for |
| --- | --- |
| Salt value in Terraform (`google_secret_manager_secret_version`) | value ends up in Terraform state → rejected |
| dbt reads Secret Manager directly | not possible in dbt-bigquery → rejected |
| **Secret version added out of band by a human; dbt-build job mounts it as env and writes `private<sfx>.reviewer_salt` before `dbt build` (chosen)** | value never in code, state, logs or compiled SQL (salt is only joined from the table); reuses the existing, tested `ingestion.common.salt` |

Implementation:
1. **Terraform (DataOps):** add dataset `private_dev` (additive; `EU`, labels `layer=private`, no partition expiry). Grant `roles/bigquery.dataEditor` to `sa-dbt-dev` only. No binding for sa-powerbi, sa-generator, sa-ingest. Extend `modules/run_jobs` with optional secret env vars and mount `reviewer-hash-salt-dev:latest` as `BIP_REVIEWER_SALT` on `dbt-build-dev` only (sa-dbt-dev already has `secretAccessor`). Add `PRIVATE_DATASET=private_dev` to that job's env.
2. **Secret value (human, one time):** the user (or DataOps after a yes on the task) runs
   `openssl rand -base64 48 | tr -d '\n' | gcloud secrets versions add reviewer-hash-salt-dev --data-file=- --project mercurial-feat-519310-t1`
   — never echoed, never pasted into a task or file.
3. **dbt-build entrypoint (Senior Data Engineer):** on the BigQuery target, run `python -m ingestion.common.salt --target bigquery:<project>.<PRIVATE_DATASET> --version ${SALT_VERSION:-1}` before `dbt build`; fail the job if `BIP_REVIEWER_SALT` is missing. `salt.py` must pass `location=BQ_LOCATION` and must not print the value.
4. Rotation changes every `reviewer_sk`; acceptable in dev, documented for prod (bump `SALT_VERSION`).

## Decision 3 — run order generator vs dbt

| Option | Against / for |
| --- | --- |
| Keep parallel, rely on yesterday's table | first run fails; hidden dependency → rejected |
| Generator reads `bronze_amazon` directly | duplicates silver parsing/dedup logic → rejected |
| Full dbt before generator, then full dbt again | two full builds per day (cost, time) |
| **Targeted dbt pre-step: `dbt-build` with `DBT_SELECT=+silver_amazon_item`, then synthetic-gen, in parallel with OBF ingestion; then full `dbt build` (chosen)** | small extra job (Amazon is a static All_Beauty snapshot); clear dependency; `DBT_SELECT` already supported by `dbt_build/job.py` |

New `daily.yaml` (DataOps):

```
ingest_in_parallel:
  obf:       ingest-obf
  synthetic: dbt-build (DBT_SELECT=+silver_amazon_item)  ->  synthetic-gen
run_dbt:     dbt-build (full)
```

Bootstrap (first deployment): `ingest-amazon-dev` must have loaded `bronze_amazon_dev` once before the first scheduled run (already done in RIH-14).

## Cost and risk

- Extra cost: one small dbt job per day plus a 1-row table and one secret version. Secret Manager list price is USD 0.06 per active version per month (Google Cloud Secret Manager pricing page); the extra BigQuery scan is bounded by `maximum_bytes_billed`. **Estimate**, not measured: negligible against the 100 EUR budget; DataOps to confirm with the first billing export.
- Risk R-W1: two concurrent executions of `dbt-build-dev` (pre-step and a manual run) could both rebuild `silver_amazon_item`. Mitigation: pre-step selects only that subtree; manual runs are documented in the runbook.
- Risk R-W2: `silver_ingest_ledger` union hides schema drift between the two ledger shapes. Mitigation: explicit column list with casts; dbt test on `source_system` accepted values.
- Recovery: all changes are additive (one dataset, one IAM binding, one secret version, job env, workflow steps). Rollback = previous image tag + previous workflow revision (docs/infra/runbook-deploy-rollback.md); `private_dev` can stay empty.

## Tasks

| # | Owner | Output | Acceptance |
| --- | --- | --- | --- |
| W1 | Senior Data Engineer | `dbt/macros/schema.sql`, `sources.yml`, `profiles.yml`, `silver_ingest_ledger.sql`, updated tests/models, `dbt_build/job.py` salt pre-step, `ingestion/common/salt.py` location | `dbt compile --target bigquery` (with `DATASET_SUFFIX=_dev`) resolves only to the datasets in the table above; local DuckDB `dbt build` and pytest still green; unmapped silver model fails compile |
| W2 | DataOps Engineer | Terraform: `private_dev` + IAM, run_jobs secret env, `daily.yaml` order; plan file | `terraform plan` shows **0 to destroy**; apply only after a yes on the task |
| W3 | Quality Control Engineer | test report for the dev run | full `dbt build --target bigquery` passes on dev; `mart_bi_dev` has no individual columns; salt value absent from logs and `target/` |
