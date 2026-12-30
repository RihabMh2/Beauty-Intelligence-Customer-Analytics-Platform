# SLOs — Beauty data platform (DRE, T3)

Status: **proposed → confirmed with adjustments below**. Nothing here was measured on GCP (no cloud actions approved on RIH-2); measured figures come from the local DuckDB run and are labelled *local*. Owner: Data Reliability Engineer. Reviewer: Data Architect.

## 1. Targets (design §8 vs. this document)
| # | Objective | Design proposal | Decision | Justification |
|---|---|---|---|---|
| SLO-1 | Marts ready by 07:00 Europe/Paris | 95 % of days / month | **Confirm 95 % for the first 90 days (measure-only period), then review toward 98 %** | Scheduler fires 05:00, so there is a 2 h window. 95 % = 1–2 late days/month, acceptable for an unproven pipeline and BI users who read dashboards in the morning. We have no GCP run-time data yet; tightening without data would be a guess. |
| SLO-2 | Successful daily runs after retries | ≥ 99 % | **Confirm**, measured over 30 rolling days | ≈ 0.3 failed run/month allowed. Retries exist at 3 levels (Scheduler 3, Workflow step 3 with backoff, Cloud Run task 1; dbt 0). 99 % is demanding only for the dbt step, which has `max_retries=0` (see gap G5). |
| SLO-3 | Data completeness (new) | — | **Add**: bronze quarantine ≤ 0.1 % of rows per file; 100 % of dbt tests on gold pass at publish time | Already enforced by `assert_quarantine_below_threshold`. A run that "succeeds" with bad data must count as a miss for SLO-1 (a mart is "ready" only if dbt build is green). |
| RPO | 24 h | **Confirm 24 h** for synthetic/OBF delta; Amazon is a static snapshot (RPO = 0 once landed) | Bronze is append-only, landing immutable with GCS versioning (noncurrent kept 30 d, `storage/main.tf`), BigQuery time travel (default 7 d; not overridden in Terraform). OBF full export is overwritten at source, so the landing copy is the **only** copy of past weekly exports → never lifecycle-delete landing. |
| RTO | 4 h | **Confirm 4 h as provisional** | Local replay (sample): Amazon meta 112,590 rows replayed in 4.1 s, dbt build 132 steps in 19.5 s (*local DuckDB, not BigQuery*). BigQuery/Cloud Run durations unknown; re-validate in a dev rehearsal (gap G2). |

Error budget (SLO-1): 30-day month → 1.5 late days. Rule: two late days in a rolling 30 days → freeze non-urgent releases to the pipeline; three → Data Architect review.

## 2. SLIs and how they are measured
| SLI | Definition | Source / measurement | Status |
|---|---|---|---|
| Freshness at 07:00 (SLO-1) | 1 if at 07:00 Paris the latest `bip-daily` execution for today's `ingest_date` is SUCCEEDED (returns `status: marts_ready`) and its end time ≤ 07:00; else 0 | Cloud Workflows execution log/`finished_execution_count`; recommended: second Cloud Scheduler job at 07:00 running a check that fails when today's execution is not SUCCEEDED → alert via `job_failed` | **Not implemented.** Existing `freshness` policy only fires after 23.5 h of absence (≈ 04:30 next day) and cannot detect a late run. Gap G1. |
| Run success (SLO-2) | SUCCEEDED / (SUCCEEDED + FAILED) workflow executions, 30 d | `workflows.googleapis.com/finished_execution_count` by `status` | Metric exists; alert `workflow_failed` exists; SLO dashboard not built |
| Run duration | end − start of workflow execution; p95 | Execution API / logs | Not measured. Needed to size the 05:00 start (G6) |
| Quarantine ratio (SLO-3) | `bronze._quarantine` rows / rows in file | dbt test `assert_quarantine_below_threshold`, `_ingest_ledger.rows_quarantined` | Test exists (local) |
| dbt test pass | failed tests at publish | `dbt build` exit code (Cloud Run job result `failed`) | OK via `job_failed` |
| Volume vs previous load | ±30 % | `assert_volume_vs_previous_load` | Test exists (local) |
| OBF source freshness | `obf_products._ingest_ts`: warn 2 d, error 8 d | `dbt source freshness` | Declared in `sources.yml`; not scheduled in the workflow (G7) |
| BigQuery cost | bytes billed / 24 h | `bytes_billed` policy; `maximum_bytes_billed` 50 GiB per query in dbt profile | Exists |

## 3. Out of scope / assumptions
Power BI refresh success and Amazon licence (R1) are not covered. Alert recipients (`alert_emails`) and the real `runbook_url` are not set in the repo; the Terraform docs link to `${runbook_url}#anchor` anchors that the new `alerting.md` provides (anchors: `workflow-failed`, `job-failed`, `freshness`, `bytes-billed`).
