# Cost effect of T2 — fitted to the 100 USD total budget

Nothing is deployed, so **no cost has been incurred**. Every figure below is an **estimate**; none is a measurement. Sources: [A] design 02 §9 (volumes: All_Beauty 134 MB gz, OBF 114 MB, 15–25 GB BigQuery for the old prod scope); [B] Google Cloud public list prices as recalled by DataOps (BigQuery on-demand about 6.25 USD/TiB with the first 1 TiB/month free, active storage about 0.02 USD/GB/month, Nearline about 0.01 USD/GB/month) — **not re-checked against the live Pricing Calculator; confirm before relying on them**; [C] DataOps proposals (quotas, caps). Budget and scope: user decisions of 2026-12-30 (100 USD in total, one project, All_Beauty only).

| Item | Driver | Estimate (USD/month) | Source |
| --- | --- | --- | --- |
| BigQuery storage, dev + prod | All_Beauty scope: well under 5 GB in total (design figure of 15–25 GB was for Beauty_and_Personal_Care, no longer in scope) | ≈ 0.1 or less | [A][B] |
| BigQuery queries | on-demand; hard daily cap 0.25 TiB/day per project (262144 MiB), 0.125 TiB/day per user; per-job `maximum_bytes_billed` dev 10 GiB, prod 50 GiB | ceiling ≈ 47 (0.25 TiB × 6.25 × 30), expected far lower: small data, first 1 TiB/month free | [B][C] |
| GCS landing + logs, dev + prod | < 1 GB each, Nearline after 30 d | < 0.1 | [A][B] |
| Cloud Run jobs | a few minutes per daily run at 2 vCPU / 4 GiB; prod only (dev scheduler is paused) | low single digits at most | [C] estimate, no measurement |
| Cloud Workflows, Scheduler | 2 scheduler jobs; the first 3 jobs per billing account are free | ≈ 0 | [B] |
| Secret Manager (2 secrets), Artifact Registry (≤ 10 recent images per repo) | | < 1 | [B] |
| Monitoring alert policies, email channels | | ≈ 0 | [B] |
| Data Access audit logs | **disabled** by default (`enable_bigquery_data_access_audit = false`) | 0 | [C] |
| Budget and quota overrides | no charge | 0 | [B] |
| **Planning total** | storage + low-usage compute; the BigQuery query ceiling is the only way to approach the budget | **well below 100; ceiling ≈ 47 + ~10** | estimate |

Safeguards that keep the project inside 100 USD: (1) the 100 USD budget with alerts at 50/90/100 % (alert only, no automatic stop); (2) BigQuery daily scan quotas; (3) `maximum_bytes_billed` per job, passed as `BQ_MAX_BYTES_BILLED` (dbt and ingestion must apply it, T1); (4) a bytes-billed alert at 128 GiB/24 h; (5) dev scheduler paused by default; (6) no test environment, no VPC-SC, no CMEK (Cloud KMS would add cost).

Changes versus the previous T2 delivery: three projects and budgets of 50/100/500 EUR (650) → one project and 100 USD; prod query quota 1 TiB/day → 0.25 TiB/day; Beauty_and_Personal_Care removed. Quota, cap and threshold values are **DataOps proposals to confirm by the Data Architect**. Generator volumes follow the user's proposition (prod 20 K customers / 200 K orders / 20 stores; dev smaller).
