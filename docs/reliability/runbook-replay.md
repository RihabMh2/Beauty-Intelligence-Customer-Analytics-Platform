# Runbook — replay (DRE, T3)

**Tested:** local DuckDB only (§5). **Not tested:** any GCP command below. A person must approve every command that writes (marked ⚠). Restore service first; save evidence (execution JSON, job logs, `bronze._ingest_ledger` rows, row counts) before changing anything.

## 0. Principles (from the code)
* Landing `gs://<env>-bip-landing/<source>/ingest_date=YYYY-MM-DD/<file>` is immutable; bronze is append-only; every file version has one row in `bronze._ingest_ledger` (key = source_system, file, Last-Modified).
* **Re-running the workflow with `{"ingest_date": d}` only helps for files that never reached the ledger** (a failed load). For a file already in the ledger the job logs `skip … already loaded`. It also re-fetches the *remote* source, it does not read the landing copy.
* `INGEST_DATE` is passed to `dbt-build` but no dbt model uses it: dbt always rebuilds from all of bronze. So "replay a day" = re-load the bronze rows of that day's files, then `dbt build`.
* Replay from the landing copy needs `tools/reliability/replay_from_landing.py` (added by this task, DuckDB path tested; the same `sink.load()` serves BigQuery but is untested). The Cloud Run jobs have **no** `--from-landing` option (gap G4).

## 1. Decide the scope
1. Affected period (`ingest_date` range), tables, and why (bad file, bug, wrong salt, deleted rows).
2. Check what is loaded: `SELECT source_system, source_file, ingest_date, rows_loaded, rows_quarantined, loaded_at FROM bronze._ingest_ledger WHERE ingest_date BETWEEN @a AND @b ORDER BY loaded_at;`
3. Cost estimate before any ⚠ step (estimate, not measured on GCP): bronze reload is a load job (free) plus a DML on the table; `dbt build` bytes are bounded by `maximum_bytes_billed` 50 GiB per query (so ≤ 50 GiB × price/TiB per query; the real bill is unknown until a dev rehearsal). Get a yes from the user before running.

## 2. Replay by ingest_date (OBF delta, synthetic, any single file)
Case A — load failed, nothing in ledger: ⚠ re-run the workflow `gcloud workflows run bip-daily --location=europe-west1 --data='{"ingest_date":"YYYY-MM-DD"}'` (idempotent; the job removes partial rows of the same file version first).
Case B — file loaded but content wrong in bronze (e.g. partial/duplicated rows) and the landing file is correct:
1. Verify the landing object: `gcloud storage objects describe gs://<env>-bip-landing/<src>/ingest_date=<d>/<file>` and compare sha256 with the ledger row. Different → stop: landing should be immutable; escalate to Data Architect (possible tampering/overwrite; restore the previous generation from GCS versioning).
2. ⚠ Delete this exact file version from bronze and the ledger, then load again (same transaction semantics as the job): `python tools/reliability/replay_from_landing.py --target bigquery:<project>.bronze --landing gs://<env>-bip-landing --source <source_system> --file <file>` (add `--dry-run` first; **BigQuery mode untested** — the script checks the sha256 of a local path, so for GCS first `gcloud storage cp` the object to a local file or extend the script; DataOps/Senior DE to confirm).
3. ⚠ `dbt build` (Cloud Run job `dbt-build`, or `gcloud run jobs execute dbt-build --region=europe-west1`). Silver/gold are tables rebuilt from bronze; only `_ingest_ts` columns change.
4. Checks: ledger row count = 1 for the file; bronze rows for the file equal `rows_loaded`; `_quarantine` = 0 for it; all dbt tests pass; gold row counts equal the pre-incident values (or the expected delta).

## 3. OBF full reload (deletions, drift)
Why: delta files never carry deletions; `bronze.obf_full_codes` holds the code list of the latest full export and silver flags products absent from it (`silver_obf_product`).
1. Check the last full: `SELECT max(loaded_at) FROM bronze._ingest_ledger WHERE source_system='open_beauty_facts' AND load_kind='full';` (error if > 8 days).
2. ⚠ `gcloud workflows run bip-daily --location=europe-west1 --data='{"obf_full": true}'` (runs `ingest-obf` with `OBF_MODE=full`, then dbt). The full file is new if its Last-Modified changed; otherwise the ledger skips it (that is correct, nothing new to load).
3. Checks: new `load_kind='full'` ledger row; `obf_full_codes` rows ≈ product count of the export; `silver_obf_product` deleted-flag count is plausible (sudden jump > 5 % of products → hold the dbt publish and ask Senior DE).
4. The weekly full is **not scheduled anywhere** in Terraform (gap G3).

## 4. Amazon one-shot reload
Static snapshot, one ledger row per file (`All_Beauty` in dev/test, `Beauty_and_Personal_Care` in prod, `meta_*`). Reload only for corruption or a new dataset version.
1. Same-version reload from landing: use §2 Case B (`--source amazon_reviews_2023 --file <name>`).
2. New version upstream (Last-Modified changed): ⚠ `gcloud run jobs execute ingest-amazon --region=europe-west1` (job env `AMAZON_CATEGORY`); a new ledger row is added next to the old one and **bronze then holds both versions of every review** — silver dedups reviews, but check `silver_amazon_review` row count and that old-version rows are intentionally kept (append-only) before accepting. Licence risk R1 applies.
3. Large: reviews file ≈ 94 MB gz for All_Beauty (local, measured); prod category is much larger (size not measured here).

## 5. What was actually run (local, 2026-12-30, scratch copy of `/tmp/bip-local/bip.duckdb` in `~/bip-replay-t3`, landing = real landed files)
Environment: DuckDB via `/tmp/venv-t1`, no cloud, no network. Raw log: `~/bip-replay-t3/replay.log`, `dbt.log`, before/after table fingerprints `before.tsv`/`after.tsv` (outside the repo).
| Step | Command | Result (measured) |
|---|---|---|
| dry-run OBF delta | `replay_from_landing.py … --source open_beauty_facts --file openbeautyfacts_products_1798420763_1798507168.json.gz --dry-run` | sha256 OK, 30 bronze rows, 0.13 s |
| replay OBF delta | same without `--dry-run` | 30 rows reloaded, 0 quarantined, 222 skipped as existing, 0.21 s |
| replay Amazon meta | `… --source amazon_reviews_2023 --file meta_All_Beauty.jsonl.gz` | 112,590 rows reloaded, 4.1 s |
| second replay (idempotency) | same again | 112,590 rows, no duplicates |
| rebuild | `dbt build` (132 steps) | PASS=132 WARN=0 ERROR=0, 19.5 s |
| compare | row count + content hash of all 40 bronze/silver/gold tables before vs after | **identical** for 38 tables; the 2 silver tables built from the replayed bronze (`silver_amazon_item`, `silver_obf_product`) differ only in the `_ingest_ts` column (verified column by column). All gold tables identical. |
Not run: replay of reviews (701,528 rows), OBF full file (113 MB gz), synthetic parquet reload, failure injection (corrupt landing file → exit code 2 path exists but was not exercised), any BigQuery/GCS call. `/tmp` is a 3.8 GB tmpfs that was 98 % full during the test; the copy was therefore made under `$HOME`.
