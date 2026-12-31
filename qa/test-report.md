# Test report — Beauty data platform (T5 / RIH-7), 2026-12-30

Plan: `qa/test-plan.md`. Raw outputs: `qa/evidence/`. Nothing was deployed, no cloud call was made, the repo was not changed except `qa/`.

## Verdicts
| Task | Verdict | One-line reason |
|---|---|---|
| **RIH-3 (T1)** ingestion, generator, dbt | **PASS with known issues** | All T1 criteria met on its own commit (`dbt build` 132/132, barcode match 0.26 %). On current `main` (75930a8) the build is **red** because of defect D-1 in the later `mart_bi` layer (RIH-11), not in T1 code. |
| **RIH-4 (T2)** IaC + CI/CD | **PASS with known issues** | fmt, validate, tflint, checkov all clean; no SA keys; IAM matches design §6. Approval gate, WIF and `plan` could not be tested. Files are not committed (D-3). |
| **RIH-5 (T3)** SLO, runbooks | **PASS with known issues** | SLOs numeric, alerts mapped, local replay reproduced. Rollback and all GCP steps NOT TESTED (the author's own verdict is "not ready for production"). |
| **RIH-6 (T4)** KPI + Power BI model | **PASS with known issues** | 7 needs covered, 69 KPIs, ODbL and "generated data" labels specified, reference SQL reconciles. 8 KPIs lack a formula (D-2). DAX/Power BI NOT TESTED. |
| **Overall gate on current `main`** | **FAIL until D-1 is fixed** | `dbt build` must be green; threshold not lowered. |

## Defects (sent back to owners)
| ID | Sev | Owner | Defect |
|---|---|---|---|
| **D-1** | **High** (build red) | RIH-11 `mart_bi` author (Senior Data Engineer) | **Steps:** export HEAD 75930a8, `VENV=/tmp/venv-t1 scripts/run_local.sh <dir>` (or `dbt build`). **Expected:** 252/252 pass. **Actual:** 251 pass, 1 error `unique_mart_dim_brand_brand_key`; `run_local.sh` exits non-zero before the barcode check. **Cause (measured):** `mart_bi.dim_brand` has two rows with `brand_key='unknown'`: the injected Unknown member (`brand_sk='-1'`) and a real brand named "Unknown" (141 Amazon + 4 OBF products, `brand_sk` b23a6a84…). Gold itself is unique (40,078 rows / 40,078 keys). Also corrupts P03/P04 brand counts and any join on `brand_key`. |
| D-2 | Low | Senior Data Analyst (T4) | `bi/kpi-catalog.md`: KPIs T04, I02, I04, I06, I07, I08, R07, R10 have an empty *Formula* cell ("idem", or the logic only inside the definition). Q01–Q08 use a shorter column layout (no grain column), so the tables are not uniform (complete, cosmetic). |
| D-3 | Medium (process) | DataOps / RIH-2 | `infra/`, `azure-pipelines.yml`, `docs/infra/`, `docs/architecture/` are **untracked** (not in git). During this test the layout changed from `infra/environments/{dev,test,prod}` to a single `infra/environments/platform` root; `infra/README.md` and `docs/reliability/runbook-rollback.md` still describe per-environment `terraform.tfvars`. Docs and code disagree. |
| D-4 | Low | DataOps (decision: Data Architect) | Least-privilege nits, not violations of §6: `sa-ingest` has `storage.objectAdmin` on the whole landing bucket (landing is meant to be immutable; create+view would be tighter); `sa-cicd` holds `projectIamAdmin` and `*.admin` roles (documented as accepted, behind approval); `sa-powerbi` has project-level `bigquery.jobUser` (required to query). |
| D-5 | Info | Data Architect | VPC Service Controls (design §6, "en prod") is now `infra/optional/vpc_sc`, off by default. Deviation is documented in the README. |

## Results by test
Commit/snapshot used: T1 = `git archive 9cdda74` (tree at test start); everything else = snapshot of working tree on top of **75930a8** (tracked + untracked, excluding `qa/`).

### T1 — RIH-3
| Test | Command / method | Result |
|---|---|---|
| Unit/e2e tests | `/tmp/venv-t1/bin/python -m pytest -q` (live tree and snapshot) | **PASS** 8 passed (35 s). `qa/evidence/pytest.txt` |
| Generator deterministic + provenance | `tests/test_generator.py::test_same_seed_identical_output`, `test_different_seed_differs`, `test_provenance_columns_on_every_table`, `test_referential_integrity_and_totals`, `test_no_real_identity_material` | **PASS** |
| Provenance in data | query of `_source_system`, `_generator_version`, `_seed` on all 8 `bronze.syn_*` and 7 generated gold tables | **PASS** (columns present on all). OBF `_license` = ODbL-1.0/DbCL-1.0/CC-BY-SA; Amazon `_license` = unspecified, internal use only |
| `dbt build` on sample, T1 commit 9cdda74 | `scripts/run_local.sh` (All_Beauty 701,528 reviews / 112,590 items, OBF full + 12 deltas, generator 5,000 customers / 50,000 orders) | **PASS** 132/132 (1 seed, 4 snapshots, 27 models, 100 tests). `run_local_T1-commit-9cdda74.log` |
| `dbt build` on HEAD 75930a8 | same | **FAIL** 251/252, D-1. `run_local_HEAD-75930a8.log` |
| Barcode match ≈ 0.26 % | `scripts/validate_barcode_match.py` (both runs) | **PASS** items=112,590, with UPC=60,252, matched=159 → **0.26 %** of UPC items, 0.14 % of all (design 01: 0.26 % / 0.14 %) |
| Ingestion idempotence (a) | re-run the 3 ingestion jobs same day | **PASS** all files "skipped"; all 14 bronze table counts identical |
| Ingestion idempotence (b) | `delete from bronze._ingest_ledger`, re-run all jobs (forces reload) | **PASS** all data tables identical (amazon_reviews 701,528; obf_products 86,444; …). Only `_ingest_ledger` differs 24→16 because the 8 `syn_*` ledger rows were deleted and not reloaded by these jobs (expected). `idempotence_counts_*.txt` |
| Gold models §5 + tests §7 | within `dbt build` | **PASS** at 9cdda74 |
| Not tested | BigQuery SQL dialect (only DuckDB); Cloud Run images/Dockerfiles not built; Amazon category Beauty_and_Personal_Care (not loaded) | NOT TESTED |

### T2 — RIH-4 (working-tree snapshot)
| Test | Command | Result |
|---|---|---|
| fmt | `terraform fmt -check -recursive -diff infra` | **PASS** rc 0 |
| validate | `init -backend=false` + `validate` on `infra/environments/platform` and `infra/bootstrap` | **PASS** both "valid" |
| tflint | `tflint --config infra/.tflint.hcl --chdir=<dir>` on root, bootstrap, 12 modules, `optional/vpc_sc` (15 dirs) | **PASS** 15× rc 0, no findings |
| checkov | `checkov --config-file infra/.checkov.yaml -d infra` (3.4.20) | **PASS** 60 passed, 0 failed, 3 skipped (CKV_GCP_81/84 CMEK per design D8 in `infra/.checkov.yaml`; CKV_GCP_62 inline on the two log-sink buckets, with reason). I did not map each of the 3 skips to a rule |
| Earlier layout | same checks on `environments/{dev,test,prod}` + bootstrap before the restructure | PASS (40 passed / 0 failed / 4 skipped); superseded |
| No SA keys | grep `google_service_account_key`, `private_key`, credentials | **PASS** none (only comments) |
| IAM least privilege (review by reading) | all `*_iam_member` in `infra/`; no `owner/editor/allUsers/allAuthenticatedUsers/_iam_binding/_iam_policy` | **PASS with notes** (D-4). Conforms to §6: bronze = ingest editor + dbt viewer; silver/gold/mart = dbt editor; `sa-powerbi` = `mart_bi` viewer + masked reader only; generator read `silver_amazon`, create-only under `synthetic/` (IAM condition); only `sa-dbt` reads policy-tagged PII and the salt secret; WIF restricted to the two exact service-connection subjects; secret has no version in code |
| CI/CD by reading | `azure-pipelines.yml` + templates; YAML parse of all 6 files | **PASS (static)**: PR runs Check + Plan for each env; Apply stages require `refs/heads/main` and not PullRequest, use `deployment` jobs with `environment: gcp-<env>`, apply the saved `tfplan` only |
| Approval really enforced | needs Azure DevOps Environment config | **NOT TESTED** |
| `terraform plan`, WIF/impersonation, apply | needs cloud credentials | **NOT TESTED** |
| Terraform 1.9.8 (pipeline pin) | validated with 1.17.3 only | **NOT TESTED** on 1.9.8 |

### T3 — RIH-5
| Test | Method | Result |
|---|---|---|
| SLOs numeric | read `slo.md` | **PASS** SLO-1 95 % by 07:00 Paris, SLO-2 ≥ 99 %, SLO-3 quarantine ≤ 0.1 %, RPO 24 h, RTO 4 h (provisional, unmeasured on GCP) |
| Replay by file/ingest_date on local sample | copy of local DB + landing; `replay_from_landing.py` dry-run, replay ×2 of OBF delta (30 rows) | **PASS** sha256 OK, 30 rows reloaded each time, table count unchanged (86,444), ledger unchanged (24) |
| Corrupted landing file | appended 1 byte to the landed file, replay | **PASS** exit code 2 "SHA MISMATCH", database unchanged |
| Alerts mapped to SLOs | read `alerting.md` vs `infra/terraform/modules/monitoring` | **PASS** 4 existing policies (workflow-failed, job-failed, freshness, bytes-billed) exist in Terraform; 6 proposed ones are labelled "proposed" (not built). `freshness` cannot detect SLO-1 lateness (G1, author's own blocker) |
| Rollback step by step | read `runbook-rollback.md` (38 lines: image, dbt, time travel) | **PASS (documented)**; **NOT TESTED** (author states "documented, untested"); references per-env tfvars (D-3) |
| Production readiness | `readiness.md` | Author's verdict: NOT READY (blockers G1, G2, G5, G10). QC agrees; not re-measured |

### T4 — RIH-6
| Test | Method | Result |
|---|---|---|
| 7 needs covered | parsed `bi/kpi-catalog.md` | **PASS** 69 KPIs: products/brands/categories 9 (P), satisfaction 12 (S), trends 6 (T), sales 16 (C), stock 8 (I), price/promo 10 (R), data reliability 8 (Q) |
| Formula + source table per KPI | same parse | **PASS with known issue**: 61/69 have formula + table; 8 have an empty formula cell (D-2) |
| Source tables exist | KPI tables vs `dbt/models/mart_bi` and DuckDB `mart_bi` schema | **PASS**: all 15 mart tables built (e.g. `fct_sales_line` 109,892 rows, `fct_review_daily` 670,162) |
| ODbL attribution | `report-spec.md` (footer on every page from measure `ODbL Attribution`), `kpi-catalog.md` §8 | **PASS (specified)**; the report itself does not exist yet |
| "Generated data" labelling | banner spec on pages 4–6/5–7 and badge on every page; `_source_system`/`data_origin` columns | **PASS (specified)** |
| Reference SQL reconciles (local run) | §10 SQL on DuckDB `run2` | S02: mart 3.960891722 = gold 3.960891722 **PASS**; I03: mart 0.0392 = gold 0.0392 **PASS**; P06: 0.002639 (0.26 %) **PASS**; C03: 2,520,135.51 excl. cancelled vs 2,621,904.26 all statuses (status list is an open item in the catalogue §9, cannot judge) |
| No individual-level data in `mart_bi` | column scan for reviewer/user/email/phone/address/name | **PASS** (only `text_length_sum`); dbt test `assert_mart_bi_no_individual_columns` passed |
| DAX, relationships, RLS, visuals | no Power BI available | **NOT TESTED** |

### Cross-cutting
| Test | Result |
|---|---|
| Secret scan | `detect-secrets` on all 177 tracked + untracked files (live) and the snapshot: 1 hit, `azure-pipelines.yml:18` — a comment containing "non-secret" (**false positive**). Regex for AWS/Google keys, private keys: none. No e-mail addresses in code other than `*.iam.gserviceaccount.com` references. `.gitignore` excludes `*.duckdb`, `.env`, tfstate, tfplan, `terraform.tfvars`. **PASS** |
| Personal data | pytest `test_no_real_identity_material`, `test_no_secret_or_salt_in_repo_sql`, `test_every_pii_column_has_policy_tag`: **PASS**. Reviewer salt is generated at run time and not printed. |

## Environment problems met (not product defects)
* `/tmp` (3.8 GB tmpfs) was full with other tasks' data; I used a scratch directory on the disk volume and did not delete anything.
* The first Terraform `validate` failed because my own TMPDIR path was too long for the plugin unix socket; fixed by using a short TMPDIR, then re-run.
* A first full run on the live tree failed because another run had added `dbt/models/mart_bi/` with a duplicate model name (commit 75930a8 now names the models with a `mart_` prefix); results above are from clean exports/snapshots.

## Next step
D-1 back to the RIH-11 owner; after the fix re-run `scripts/run_local.sh` (expect 252/252) and update the T1 verdict. D-2/D-3 to T4 and DataOps. Data Architect to decide D-4/D-5.
