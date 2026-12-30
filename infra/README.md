# Infrastructure (T2)

Terraform for GCP and Azure DevOps CI/CD. **One existing GCP project** (display name `Customer-Analytics-Platform`, region `europe-west1`),
**one root configuration**, **100 USD total budget**, **All_Beauty only**: these are the user's decisions of 2026-12-30
(`docs/architecture/02-architecture-design.md`, "Décisions utilisateur").

```
infra/
  terraform/modules/   apis storage bigquery service_accounts wif artifact_registry run_jobs
                       orchestration governance monitoring cost_controls + platform (one environment)
  environments/platform/   THE root config: project-wide resources once + module "env" for_each dev, prod. Remote state in GCS.
  bootstrap/           one-time state bucket in the project
  optional/vpc_sc/     NOT active (see below)
  pipelines/           templates, drift pipeline, helper scripts (../azure-pipelines.yml at repo root)
```

## dev / prod inside one project
- Datasets carry the suffix: `bronze_amazon_dev`, `mart_bi_prod`, ... Runtime service accounts too: `sa-dbt-dev`, `sa-dbt-prod`, ... Bucket `dev-bip-landing` / `prod-bip-landing`, jobs `dbt-build-dev`, workflow and scheduler `bip-daily-dev|prod`, secret `reviewer-hash-salt-dev|prod`.
- Dataset IAM is per dataset, so `sa-*-dev` cannot touch `*_prod` datasets (and vice versa). Project-level roles (`jobUser`, log writer) are shared by nature of one project; there is no project-level isolation.
- Cloud Run jobs receive `ENV` and `DATASET_SUFFIX` (`_dev`/`_prod`). **T1 follow-up (Senior Data Engineer):** dbt and ingestion must append `DATASET_SUFFIX` to dataset names (today they use unsuffixed names).
- No test environment: with one project and 100 USD it would add duplicated datasets and jobs without extra isolation. A test run can use `dev`. It can be added later by allowing `test` in `var.environments`.
- Shared once: APIs, WIF pool and the two CI identities (`sa-cicd`, `sa-cicd-plan`), Artifact Registry, monitoring alerts, the budget, BigQuery quotas, PII taxonomy and masking policies.
- Both environments are in one state and one apply. Prod scheduler is active by default; dev scheduler is paused (`scheduler_paused`).

## Decisions and differences from the design
- **Projects are never created by Terraform.** `project_id` is required, has no default and must be the real project ID (the display name is not the ID; to be verified before any plan).
- **Retention 400 days** is a lifecycle delete rule (not a locked bucket retention policy, which is irreversible).
- **IAM (design §6):** datasets get `_iam_member` bindings only. sa-ingest: bronze_* editor + landing objectAdmin. sa-dbt: bronze viewer, silver/gold/mart_bi editor, landing viewer, salt secret accessor, raw-PII policy-tag reader. sa-generator: silver_amazon viewer, landing `synthetic/` create-only. sa-powerbi: **mart_bi viewer only** + `jobUser`, masked reader of PII policies. All runtime SAs have `bigquery.jobUser` + log writer at project level.
- **Extra accounts beyond the five in the design:** `sa-cicd-plan` (read-only, for PR plans and drift) and `sa-workflow` (Workflows/Scheduler executor). The plan/apply split follows the DataOps standard.
- **No SA keys:** no `google_service_account_key` resource exists. Azure DevOps authenticates through a WIF pool provider restricted to the two exact service-connection subjects `sc://<org>/<project>/gcp-{plan,apply}` and then impersonates sa-cicd-plan / sa-cicd.
  Issuer `https://vstoken.dev.azure.com/<org-guid>` and subject format are from Microsoft/Google documentation as I know it; **verify against current docs when the first service connection is created** (not testable without an Azure DevOps org).
- **sa-cicd is broad** (admin roles on the services it manages, incl. `projectIamAdmin`) because it creates IAM. It is only reachable from the apply stage, which sits behind Environment approvals. Tightening with IAM conditions is a follow-up.
- **CMEK and VPC-SC are out of the active config** (user decision; cost and organisation to confirm). No CMEK resources exist (checkov CKV_GCP_81/84 skipped in `infra/.checkov.yaml`, D8). The VPC-SC module was moved to `infra/optional/vpc_sc/` and is not referenced by the root; see "Optional follow-ups". Two log-sink buckets skip CKV_GCP_62 inline.
- **Quotas:** `maximum_bytes_billed` per job is passed as env `BQ_MAX_BYTES_BILLED` (dbt/ingestion must apply it, T1); project and per-user daily BigQuery quotas are set through quota overrides (google-beta).
- **Freshness alert** is a coarse "no successful daily run in 23.5 h" alert. A 07:00-specific check awaits the DRE alerting spec (T3).
- **Budget:** one `google_billing_budget` of **100 USD in total**, alerts at 50/90/100 % (no forecast rule), created only when `billing_account_id` is supplied. The billing account id is **never committed**: pipeline secret variable (`billing_account_id` in group `bip-infra-config`, mapped to `TF_VAR_billing_account_id`) or a git-ignored `terraform.tfvars`. A budget only alerts, it does not stop spending; BigQuery daily scan quotas and `maximum_bytes_billed` are the hard caps (`docs/infra/cost-estimate.md`).
- **Amazon category:** `amazon_category` defaults to `All_Beauty` (root and module); `Beauty_and_Personal_Care` is not used anywhere.

## Optional follow-ups (not active)
- **VPC-SC:** `infra/optional/vpc_sc/` (dry-run perimeter). To adopt: needs an Access Context Manager policy (organisation-level), the project number, ingress rules for the CI runner and Power BI, and `accesscontextmanager.googleapis.com`; then add a module block in `environments/platform/main.tf`.
- **CMEK:** not implemented. Would need Cloud KMS keys per dataset/bucket/registry and `roles/cloudkms.cryptoKeyEncrypterDecrypter` for the service agents; adds Cloud KMS cost.
- BigQuery Data Access audit logs: `enable_bigquery_data_access_audit` (default false, Logging cost).

## Use
```
# one-time, by a person with owner rights on the project (not the pipeline, not an agent):
terraform -chdir=infra/bootstrap init && terraform -chdir=infra/bootstrap plan -var project_id=<real-project-id>
# then
cd infra/environments/platform
cp terraform.tfvars.example terraform.tfvars   # git-ignored; set the real project_id
terraform init -backend-config="bucket=<project-id>-tfstate"
TF_VAR_billing_account_id=<from your secret store> terraform plan -out=tfplan   # apply only through the pipeline
```
Chicken-and-egg: `sa-cicd`, `sa-cicd-plan` and the WIF pool are created by Terraform itself, so the very first apply must be done by a person with project owner rights (after review); later applies run through the pipeline.
Pipeline variable group `bip-infra-config`: `project_id`, `state_bucket`, `wif_provider`, `alert_emails_json`, `ado_organization_id`, `ado_organization_name`, `ado_project_name`, and the secret `billing_account_id`.
Azure DevOps setup (people): service connections `gcp-plan` / `gcp-apply` (workload identity federation), Environment `gcp-platform` with required-reviewer approval, branch policy requiring the PR stages, restricted access to plan artifacts.
Day-2: `infra/pipelines/drift.yml` (nightly, exit code 2 = drift). Runbook and rollback: `docs/infra/runbook-deploy-rollback.md`. Cost: `docs/infra/cost-estimate.md`. Local check results: `docs/infra/local-checks.md`.
