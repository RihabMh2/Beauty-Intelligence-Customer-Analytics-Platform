# Runbook — rollback (DRE, T3)

**Tested: nothing on GCP.** Commands below are plans for a person to approve; ⚠ = writes/changes state. Infra-side rollback (Terraform, state, scheduler pause) is in `docs/infra/runbook-deploy-rollback.md` — this runbook covers application and data. First action in any incident: stop the bleeding (⚠ pause the Scheduler via `scheduler_paused=true` through the pipeline, or accept the next run if harmless), save evidence, then roll back.

## 1. Cloud Run job image (ingest-*, synthetic-gen, dbt-build)
Images are `${repository}/<job>:${image_tag}` (never `latest`).
1. Find the last good tag: Artifact Registry tags + the last SUCCEEDED execution's image (`gcloud run jobs executions describe <exec> --region=europe-west1 --format='value(template.template.containers[0].image)'`).
2. Preferred (state stays consistent): ⚠ set `image_tag` to the previous tag in the environment `terraform.tfvars`, PR → plan → approval → apply (`runbook-deploy-rollback.md`).
3. Emergency only, with approval of the Data Architect: ⚠ `gcloud run jobs update <job> --image <repo>/<job>:<good_tag> --region=europe-west1`, then fix Terraform within the same day or the drift pipeline will flag it.
4. Re-run the failed day: workflow with `{"ingest_date": d}` (see replay runbook §2).
Gap: only `ingest-amazon` and `ingest-obf` have Dockerfiles in the repo; `synthetic-gen` and `dbt-build` images are not defined (G5), so no rollback is possible for them until they exist.

## 2. dbt release (models)
The dbt project is versioned by git tag, shipped inside the `dbt-build` image (to be confirmed: no Dockerfile yet). Rollback = deploy the image built from the previous tag (§1), then rebuild gold: ⚠ `dbt build` (silver/gold are tables rebuilt from bronze, so a code rollback + rebuild restores correct content without touching bronze). Use `--full-refresh` only for incremental/snapshot models if the schema changed; **do not full-refresh snapshots** (they hold SCD2 history that cannot be rebuilt from bronze).
Checks after: all dbt tests pass; compare gold row counts with the last good `run_results`/ledger values.

## 3. Gold data — BigQuery time travel and snapshots
Time travel window: default **7 days** (not set in Terraform; to be made explicit, G8). Table snapshots are **not** created anywhere today (G8).
1. Read-only check of the previous state: `SELECT COUNT(*) FROM \`proj.gold.fct_order_line\` FOR SYSTEM_TIME AS OF TIMESTAMP '<ts before incident>';`
2. ⚠ Restore by copy (does not overwrite): `CREATE TABLE \`proj.gold.fct_order_line_restore_<date>\` AS SELECT * FROM \`proj.gold.fct_order_line\` FOR SYSTEM_TIME AS OF TIMESTAMP '<ts>';` — validate counts and a sample, then with approval ⚠ `CREATE OR REPLACE TABLE … CLONE` or swap names (`ALTER TABLE … RENAME TO`). A table that was **dropped** or **replaced with a changed schema** may not be restorable by time travel; use `bq cp proj:gold.t@<epoch_ms> proj:gold.t_restore` within 7 days.
3. Preferred long-term: a daily ⚠ `CREATE SNAPSHOT TABLE gold_snapshots.<t>_<yyyymmdd> CLONE gold.<t> OPTIONS(expiration_timestamp=…)` before `dbt-build` (needs DataOps task; cost = changed bytes only).
4. Gold is derived: if bronze is intact the cheapest rollback is often code rollback (§2) + rebuild, not restoring tables.
5. Authorized views/`mart_bi` keep working if you restore in place; a rename breaks view references — check Power BI.

## 4. Bronze / landing
* Wrong rows loaded: replay runbook §2 Case B (delete exact file version + reload from landing).
* Landing object overwritten/deleted: GCS versioning, ⚠ `gcloud storage cp gs://<bucket>/<obj>#<generation> gs://<bucket>/<obj>` (noncurrent versions kept 30 days per `storage/main.tf`; bucket must keep versioning on). After 30 days a lost OBF weekly export cannot be recovered.
* Salt rotation damage (reviewer hashes): salt lives in Secret Manager; rotating changes `reviewer_sk` across gold. Roll back by restoring the previous secret version and rebuilding silver/gold; never log the salt.

## 5. Decision table
| Symptom | Fastest safe action |
|---|---|
| New image fails, data untouched | §1 image rollback, re-run day |
| Gold wrong after dbt release, bronze fine | §2 deploy previous tag + `dbt build` |
| Gold table corrupted/deleted by hand, < 7 d | §3 time travel restore into a new table, validate, swap |
| Bronze polluted by one file | replay runbook §2 B |
| Landing file lost | §4 GCS generation restore (≤ 30 d) |
Never: edit state by hand, truncate bronze, drop snapshots, run `--full-refresh` on snapshots.
