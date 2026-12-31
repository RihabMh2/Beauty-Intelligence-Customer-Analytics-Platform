# One environment (dev or prod) inside the single, pre-existing GCP project. Everything that exists once per project
# (APIs, WIF pool, CI identities, Artifact Registry, monitoring, budget, quotas, taxonomy) lives in the root config.
# Isolation between dev and prod = dataset suffix (_dev/_prod) + separate service accounts (-dev/-prod) + separate
# bucket, jobs, workflow, scheduler and salt secret.
locals {
  labels = {
    env    = var.env
    domain = "beauty-analytics"
  }

  sfx = "_${var.env}"

  datasets = {
    "bronze_amazon${local.sfx}"    = { layer = "bronze", data_origin = "amazon_reviews", description = "Raw Amazon Reviews 2023 (append-only, JSON + ingestion metadata)." }
    "bronze_obf${local.sfx}"       = { layer = "bronze", data_origin = "open_beauty_facts", description = "Raw Open Beauty Facts (ODbL), append-only." }
    "bronze_synthetic${local.sfx}" = { layer = "bronze", data_origin = "synthetic_generator", description = "Raw generated operational tables (orders, stock, prices, promotions)." }
    "silver_amazon${local.sfx}"    = { layer = "silver", data_origin = "amazon_reviews", description = "Typed, deduplicated Amazon data; reviewer key pseudonymised." }
    "silver_obf${local.sfx}"       = { layer = "silver", data_origin = "open_beauty_facts", description = "Typed, normalised Open Beauty Facts." }
    "silver_synthetic${local.sfx}" = { layer = "silver", data_origin = "synthetic_generator", description = "Typed generated data; PII columns carry policy tags." }
    "gold_core${local.sfx}"        = { layer = "gold", data_origin = "mixed", description = "Star schema: conformed dimensions and facts." }
    "private${local.sfx}"          = { layer = "private", data_origin = "reviewer_salt", description = "Reviewer hash salt table; readable and writable by sa-dbt only (ADR 05)." }
    "mart_bi${local.sfx}"          = { layer = "mart", data_origin = "mixed", description = "Authorized views and aggregates for Power BI (only dataset sa-powerbi reads)." }
  }

  bucket_name = coalesce(var.landing_bucket_name, "${var.env}-bip-landing")

  common_env = {
    GCP_PROJECT    = var.project_id
    GCP_REGION     = var.region
    BQ_LOCATION    = var.bq_location
    LANDING_BUCKET = local.bucket_name
    ENV            = var.env
    # dev and prod share one project: every dataset id carries this suffix (bronze_amazon_dev, mart_bi_prod, ...).
    DATASET_SUFFIX = local.sfx
    # dbt and ingestion must set maximum_bytes_billed on every query job (see docs/infra/cost-estimate.md).
    BQ_MAX_BYTES_BILLED = tostring(var.job_max_bytes_billed)
    SALT_SECRET_ID      = var.salt_secret_id
  }
}

module "storage" {
  source              = "../storage"
  project_id          = var.project_id
  bucket_name         = local.bucket_name
  region              = var.region
  retention_days      = var.retention_days
  nearline_after_days = 30
  labels              = merge(local.labels, { data_origin = "mixed" })
}

module "bigquery" {
  source                           = "../bigquery"
  project_id                       = var.project_id
  location                         = var.bq_location
  datasets                         = local.datasets
  bronze_partition_expiration_days = var.retention_days
  labels                           = local.labels
}

module "service_accounts" {
  source                  = "../service_accounts"
  project_id              = var.project_id
  env                     = var.env
  datasets                = module.bigquery.dataset_ids
  generator_read_datasets = ["silver_amazon${local.sfx}"]
  landing_bucket          = module.storage.landing_bucket
  cicd_apply_email        = var.cicd_apply_email
}

module "run_jobs" {
  source                        = "../run_jobs"
  project_id                    = var.project_id
  region                        = var.region
  image_repository              = var.image_repository
  image_tag                     = var.image_tag
  invoker_service_account_email = module.service_accounts.emails["sa-workflow"]
  common_env                    = local.common_env
  deletion_protection           = var.env == "prod"
  labels                        = local.labels

  jobs = {
    "ingest-amazon-${var.env}" = {
      image                 = "ingest-amazon"
      service_account_email = module.service_accounts.emails["sa-ingest"]
      cpu                   = "2"
      memory                = "4Gi"
      timeout               = "3600s"
      max_retries           = 1
      env                   = { AMAZON_CATEGORY = var.amazon_category }
    }
    "ingest-obf-${var.env}" = {
      image                 = "ingest-obf"
      service_account_email = module.service_accounts.emails["sa-ingest"]
      cpu                   = "2"
      memory                = "4Gi"
      timeout               = "3600s"
      max_retries           = 1
      env                   = {}
    }
    "synthetic-gen-${var.env}" = {
      image                 = "synthetic-gen"
      service_account_email = module.service_accounts.emails["sa-generator"]
      cpu                   = "2"
      memory                = "4Gi"
      timeout               = "3600s"
      max_retries           = 1
      env                   = var.synthetic_volume
    }
    "dbt-build-${var.env}" = {
      image                 = "dbt-build"
      service_account_email = module.service_accounts.emails["sa-dbt"]
      cpu                   = "2"
      memory                = "4Gi"
      timeout               = "3600s"
      max_retries           = 1 # dbt build is idempotent (tables rebuilt); one retry covers transient BigQuery errors (gap G5)
      env                   = { PRIVATE_DATASET = "private${local.sfx}" }
      # Secret mounted as env var on this job only (ADR 05 decision 2); sa-dbt already has secretAccessor (governance).
      secret_env = { BIP_REVIEWER_SALT = { secret = var.salt_secret_id, version = "latest" } }
    }
  }
}

module "orchestration" {
  source                         = "../orchestration"
  project_id                     = var.project_id
  region                         = var.region
  env                            = var.env
  workflow_service_account_id    = module.service_accounts.names["sa-workflow"]
  workflow_service_account_email = module.service_accounts.emails["sa-workflow"]
  schedule                       = var.schedule
  paused                         = var.scheduler_paused
  labels                         = local.labels
  depends_on                     = [module.run_jobs]
}
