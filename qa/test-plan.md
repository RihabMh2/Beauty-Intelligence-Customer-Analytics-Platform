# Test plan — Beauty data platform (T5 / RIH-7)

Scope: deliverables of RIH-3 (T1), RIH-4 (T2), RIH-5 (T3), RIH-6 (T4). Criteria come from `docs/architecture/03-task-breakdown.md`; design from `02-architecture-design.md`.
Hard limits: nothing that creates cloud resources, costs money or changes IAM. No `terraform plan/apply`, no GCP/BigQuery/Azure DevOps calls. Public HTTPS downloads of the source samples only. BigQuery is emulated by DuckDB.
Verdict scale: **PASS**, **PASS with known issues**, **FAIL**. A check that was not run is "NOT TESTED", never a pass.

## Order (highest risk first)
| # | Risk | Task | Test | Pass criterion |
|---|---|---|---|---|
| 1 | Pipeline cannot be rebuilt / build red | T1 | `scripts/run_local.sh` end to end on All_Beauty + OBF + generated data, from a clean export of the git tree | `dbt build` exit 0, 0 errors |
| 2 | Duplicates on re-run | T1 | (a) re-run ingestion, (b) wipe ledger and force a reload; bronze row counts before/after | identical counts |
| 3 | Wrong product matching | T1 | `scripts/validate_barcode_match.py` | ≈ 0.26 % of UPC items (0.14 % of all) |
| 4 | Generator not reproducible / unlabelled synthetic data | T1 | pytest: same seed = same output, different seed differs, provenance columns on every table, referential integrity; provenance columns present in bronze and gold | all pass |
| 5 | Secrets / personal data in code | all | `detect-secrets` on every tracked + untracked file; regex for key/token/e-mail patterns; `.gitignore` review; pytest PII checks | 0 true positives |
| 6 | Over-privileged IAM, keys | T2 | Read of every IAM binding in `infra/`, compared to design §6; grep for owner/editor/allUsers/`google_service_account_key` | conforms, no keys |
| 7 | IaC invalid or insecure | T2 | `terraform fmt -check`, `init -backend=false` + `validate`, `tflint` (every module and root), `checkov` | 0 errors / 0 failed checks |
| 8 | CI/CD gate missing | T2 | Read `azure-pipelines.yml` + templates; YAML parse | PR = check+plan only; apply only on main, behind Environment approval |
| 9 | Replay / rollback unproven | T3 | Re-run `tools/reliability/replay_from_landing.py` on a copy of the DB (dry-run, replay ×2, corrupted landing file); read SLO, alert and rollback docs | idempotent, exit 2 on sha mismatch; SLOs numeric; alerts mapped |
| 10 | KPIs do not cover the 7 needs / wrong numbers | T4 | Parse the catalogue per need; check formula + source table per KPI; run the reference SQL (§10) against the local `mart_bi` and gold | all 7 needs covered; reference SQL reconciles |
| 11 | Licence/labelling | T4 | Search report spec + KPI catalogue for ODbL footer and "generated data" banners; licence columns in bronze | present in specs and data |

## Method notes
* The shared workspace changes while tests run (other runs commit and move files). Every result below states the commit/snapshot it was run on.
* Heavy work was done outside `/tmp` (full tmpfs, owned by other tasks) in a scratch directory; the repo was not modified except for `qa/`.
* Tool versions: terraform 1.17.3 (pipeline pins 1.9.8, `versions.tf` allows >= 1.9, < 2.0), tflint 0.66.0 + google ruleset 0.30.0, checkov 3.4.20 (same as pipeline), detect-secrets, dbt-core 1.12.8 + dbt-duckdb 1.12.0, duckdb 2.0.1, pytest 9.2.0, Python 3.14.4.

## Not testable here (always reported as NOT TESTED)
Any GCP/BigQuery behaviour (SQL dialect, policy tags, masking, IAM as applied, VPC-SC), `terraform plan/apply`, Workload Identity Federation with Azure DevOps, Azure DevOps Environment approvals and branch policies, alert firing, Power BI (DAX, relationships, RLS, visuals), image rollback and BigQuery time travel.
