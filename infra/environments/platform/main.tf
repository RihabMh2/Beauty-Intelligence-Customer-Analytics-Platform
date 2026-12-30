# Single root configuration for the single existing project. Both environments (dev, prod) are instances of the
# `platform` module; project-wide resources are created once here. See infra/README.md.
provider "google" {
  project = var.project_id
  region  = var.region
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}

locals {
  labels = {
    domain = "beauty-analytics"
  }

  required_apis = [
    "bigquery.googleapis.com",
    "bigquerydatapolicy.googleapis.com",
    "storage.googleapis.com",
    "run.googleapis.com",
    "workflows.googleapis.com",
    "workflowexecutions.googleapis.com",
    "cloudscheduler.googleapis.com",
    "artifactregistry.googleapis.com",
    "secretmanager.googleapis.com",
    "datacatalog.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "sts.googleapis.com",
    "monitoring.googleapis.com",
    "logging.googleapis.com",
    "serviceusage.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "billingbudgets.googleapis.com",
    "compute.googleapis.com",
  ]
}

module "apis" {
  source     = "../../terraform/modules/apis"
  project_id = var.project_id
  apis       = local.required_apis
}

# --- Once per project ---

module "wif" {
  source                       = "../../terraform/modules/wif"
  project_id                   = var.project_id
  ado_organization_id          = var.ado_organization_id
  ado_organization_name        = var.ado_organization_name
  ado_project_name             = var.ado_project_name
  ado_apply_service_connection = var.ado_apply_service_connection
  ado_plan_service_connection  = var.ado_plan_service_connection
  depends_on                   = [module.apis]
}

module "artifact_registry" {
  source     = "../../terraform/modules/artifact_registry"
  project_id = var.project_id
  region     = var.region
  labels     = local.labels
  reader_service_accounts = merge([
    for e in var.environments : {
      "ingest-${e}"    = module.env[e].service_account_emails["sa-ingest"]
      "dbt-${e}"       = module.env[e].service_account_emails["sa-dbt"]
      "generator-${e}" = module.env[e].service_account_emails["sa-generator"]
    }
  ]...)
  depends_on = [module.apis]
}

module "governance" {
  source                            = "../../terraform/modules/governance"
  project_id                        = var.project_id
  region                            = var.region
  raw_pii_reader_emails             = { for e in var.environments : e => module.env[e].service_account_emails["sa-dbt"] }
  masked_reader_emails              = { for e in var.environments : e => module.env[e].service_account_emails["sa-powerbi"] }
  enable_bigquery_data_access_audit = var.enable_bigquery_data_access_audit
  labels                            = local.labels
  depends_on                        = [module.apis]
}

module "monitoring" {
  source                             = "../../terraform/modules/monitoring"
  project_id                         = var.project_id
  alert_emails                       = var.alert_emails
  bytes_billed_alert_threshold_bytes = var.bytes_billed_alert_threshold_bytes
  labels                             = local.labels
  depends_on                         = [module.apis]
}

module "cost_controls" {
  source                           = "../../terraform/modules/cost_controls"
  project_id                       = var.project_id
  billing_account_id               = var.billing_account_id
  monthly_budget                   = var.monthly_budget
  currency_code                    = var.budget_currency
  notification_channel_ids         = module.monitoring.notification_channel_ids
  query_usage_per_day_mib          = var.query_usage_per_day_mib
  query_usage_per_user_per_day_mib = var.query_usage_per_user_per_day_mib
  depends_on                       = [module.apis]
}

# --- Once per environment (dev, prod) ---

module "env" {
  source   = "../../terraform/modules/platform"
  for_each = var.environments

  env                  = each.key
  project_id           = var.project_id
  region               = var.region
  image_repository     = module.artifact_registry.repository_url
  image_tag            = var.image_tag
  amazon_category      = var.amazon_category
  synthetic_volume     = var.synthetic_volume[each.key]
  scheduler_paused     = var.scheduler_paused[each.key]
  job_max_bytes_billed = var.job_max_bytes_billed[each.key]
  salt_secret_id       = "reviewer-hash-salt-${each.key}"
  cicd_apply_email     = module.wif.apply_service_account_email

  depends_on = [module.apis]
}
