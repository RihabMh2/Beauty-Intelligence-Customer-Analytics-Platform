# Runbook – deployment and rollback (infra)

## Deploy
1. PR → pipeline runs Check (fmt, validate, tflint, checkov) and Plan of the single root configuration (dev and prod together). Read `plan.txt` and `destructive.txt` in the plan artifacts; **any destroy/replace must be justified in the PR**.
2. Merge to `main` → Plan again, then `Apply`. The apply waits for the required-reviewer approval on Environment `gcp-platform` and applies exactly the published `tfplan` (it covers dev and prod: check the resources of both in the plan).
3. Verify: workflows `bip-daily-dev` and `bip-daily-prod` exist, scheduler job state as expected, alert policies listed, `terraform plan` shows no changes (drift pipeline green).

## Rollback
- **Config change:** revert the commit on `main`; the pipeline plans and applies the reverse change (same approvals). Check the plan for destroys before approving.
- **Image / job config:** set `image_tag` to the previous tag (pipeline variable or git-ignored tfvars) (or redeploy the previous tag); do not use `latest`.
- **Bad apply left partial state:** do not edit state by hand. Back up the state object (bucket is versioned: restore previous generation of `bip/platform/default.tfstate`), then re-run plan.
- **Stateful resources** (landing bucket, datasets): `prevent_destroy`, non-empty datasets cannot be deleted; recover data from GCS versioning (noncurrent versions 30 days) or BigQuery time travel (7 days).
- **Scheduler:** to stop daily runs quickly, pause the Cloud Scheduler job (set `scheduler_paused = { dev = true, prod = true }` via the pipeline).

## Alerts (anchors referenced by alert documentation)
- **workflow-failed / job-failed:** open the failed execution in Cloud Workflows/Cloud Run, fix, then re-run the workflow with `{"ingest_date": "YYYY-MM-DD"}` (replay is idempotent; bronze is append-only). Detail: DRE runbooks (T3).
- **freshness:** check scheduler and last workflow execution; trigger manually if needed.
- **bytes-billed:** find the query in BigQuery job history (Power BI refresh or dbt full refresh), pause the offender; quotas cap the damage.

## Handoffs
QC: plan output (pipeline artifacts), `azure-pipelines.yml`, this rollback section. DRE: alert policies in `modules/monitoring`.

## Budget
The single 100 USD budget alerts at 50/90/100 % to the monitoring email channels and to billing admins. It does not stop spend. If it fires: pause both schedulers, check BigQuery job history (bytes billed), then decide with the Data Architect. The billing account id is only in the pipeline secret variable, never in git or logs.
