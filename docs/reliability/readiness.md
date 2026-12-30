# Production readiness verdict (DRE, T3, 2026-12-30)

**Verdict: NOT READY for production.** Monitoring: partial. Replay: tested locally only. Rollback: documented, untested, partly impossible today.

| Area | Verdict | Evidence |
|---|---|---|
| Monitoring | **Not ready** | 4 alert policies exist in Terraform (reviewed by reading, never applied/fired). SLO-1 (07:00) is not measurable: the `freshness` policy only fires after 23.5 h. No recipients/runbook URL configured in repo. |
| Replay | **Partly ready (local)** | OBF delta + Amazon meta replayed from landing on DuckDB, dbt 132/132 pass, gold identical (`runbook-replay.md` §5). No GCS/BigQuery replay, no failure injection, no OBF-full/Amazon-reviews/synthetic replay. |
| Rollback | **Not ready** | No GCP rehearsal; no table snapshots; `dbt-build` and `synthetic-gen` have no image definition. |
| Runbooks | Written, not exercised by a second person | |

## Open gaps (owner → action)
| ID | Gap | Owner | Priority |
|---|---|---|---|
| G1 | No 07:00 freshness check (`slo1-late`); current `freshness` alert is ~21 h too slow for SLO-1 | DataOps (Terraform) | blocker |
| G2 | RTO/duration unmeasured on GCP; need a dev rehearsal of replay + rollback (needs user approval on RIH-2 for cloud cost) | DRE + DataOps | blocker |
| G3 | Weekly OBF full export is not scheduled (only manual `obf_full:true`); deletions never detected otherwise | DataOps (Scheduler/Workflow) | high |
| G4 | Jobs cannot replay from landing (they re-fetch the remote source and skip ledgered files); `INGEST_DATE` is ignored by dbt. Add a `--from-landing` option or promote `tools/reliability/replay_from_landing.py` with GCS support | Senior Data Engineer | high |
| G5 | No Dockerfile for `dbt-build` and `synthetic-gen`; dbt job has `max_retries=0` | Senior DE / DataOps | blocker |
| G6 | Run duration p95 unknown; 05:00 start leaves 2 h | DRE after first dev runs | medium |
| G7 | `dbt source freshness` not part of the workflow | Senior DE / QC | medium |
| G8 | No gold table snapshots; time travel window not explicit in Terraform | DataOps | medium |
| G9 | Proposed alerts (`slo1-late`, `quarantine-high`, `volume-anomaly`, `obf-full-missed`, `job-duration`, `scheduler-paused`) not built; QC to confirm data-quality alert ownership | DataOps / QC | high |
| G10 | `alert_emails` and `runbook_url` values; on-call/escalation names | Data Architect / user | blocker |

Re-assess readiness when G1, G2, G5, G10 are closed.
