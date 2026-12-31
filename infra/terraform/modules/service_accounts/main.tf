locals {
  accounts = {
    "sa-ingest"    = "Runs ingest-amazon and ingest-obf Cloud Run jobs; writes landing and bronze."
    "sa-dbt"       = "Runs dbt-build; reads bronze, writes silver/gold/mart_bi."
    "sa-generator" = "Runs synthetic-gen; reads silver_amazon, writes landing synthetic/ prefix."
    "sa-powerbi"   = "Power BI service; reads mart_bi only."
    "sa-workflow"  = "Cloud Workflows and Cloud Scheduler identity; executes Cloud Run jobs."
  }

  bronze = [for k, v in var.datasets : k if v == "bronze"]
  silver = [for k, v in var.datasets : k if v == "silver"]
  gold   = [for k, v in var.datasets : k if v == "gold"]
  mart   = [for k, v in var.datasets : k if v == "mart"]

  private = [for k, v in var.datasets : k if v == "private"]

  # dataset-level bindings: "<sa>|<dataset>|<role>"
  dataset_bindings = merge(
    { for d in local.bronze : "ingest|${d}" => { sa = "sa-ingest", dataset = d, role = "roles/bigquery.dataEditor" } },
    { for d in local.bronze : "dbt-r|${d}" => { sa = "sa-dbt", dataset = d, role = "roles/bigquery.dataViewer" } },
    { for d in concat(local.silver, local.gold, local.mart) : "dbt-w|${d}" => { sa = "sa-dbt", dataset = d, role = "roles/bigquery.dataEditor" } },
    # private layer (reviewer salt table): sa-dbt ONLY. Deliberately no sa-ingest, sa-generator or sa-powerbi binding.
    { for d in local.private : "dbt-private|${d}" => { sa = "sa-dbt", dataset = d, role = "roles/bigquery.dataEditor" } },
    { for d in var.generator_read_datasets : "gen|${d}" => { sa = "sa-generator", dataset = d, role = "roles/bigquery.dataViewer" } },
    { for d in local.mart : "pbi|${d}" => { sa = "sa-powerbi", dataset = d, role = "roles/bigquery.dataViewer" } },
  )

  # project-level roles. jobUser only lets a principal run its own queries; data access stays dataset-level.
  project_roles = merge(
    { for sa in ["sa-ingest", "sa-dbt", "sa-generator", "sa-powerbi"] : "${sa}|jobuser" => { sa = sa, role = "roles/bigquery.jobUser" } },
    { for sa in ["sa-ingest", "sa-dbt", "sa-generator", "sa-workflow"] : "${sa}|logwriter" => { sa = sa, role = "roles/logging.logWriter" } },
  )
}

# Runtime service accounts of ONE environment. dev and prod share the project, so every account id carries the
# environment suffix (sa-dbt-dev, sa-dbt-prod). CI/CD identities are shared and live in the wif module.
# Service accounts only. No google_service_account_key resource anywhere: no keys exist.
resource "google_service_account" "this" {
  for_each     = local.accounts
  project      = var.project_id
  account_id   = "${each.key}-${var.env}"
  display_name = "${each.key}-${var.env}"
  description  = "${each.value} (${var.env})"
}

resource "google_bigquery_dataset_iam_member" "this" {
  for_each   = local.dataset_bindings
  project    = var.project_id
  dataset_id = each.value.dataset
  role       = each.value.role
  member     = "serviceAccount:${google_service_account.this[each.value.sa].email}"
}

resource "google_project_iam_member" "this" {
  for_each = local.project_roles
  project  = var.project_id
  role     = each.value.role
  member   = "serviceAccount:${google_service_account.this[each.value.sa].email}"
}

# Landing bucket
resource "google_storage_bucket_iam_member" "ingest" {
  bucket = var.landing_bucket
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.this["sa-ingest"].email}"
}

resource "google_storage_bucket_iam_member" "dbt_read" {
  bucket = var.landing_bucket
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.this["sa-dbt"].email}"
}

resource "google_storage_bucket_iam_member" "generator_write" {
  bucket = var.landing_bucket
  role   = "roles/storage.objectCreator"
  member = "serviceAccount:${google_service_account.this["sa-generator"].email}"

  condition {
    title       = "synthetic-prefix-only"
    description = "Generator may only create objects under synthetic/."
    expression  = "resource.name.startsWith(\"projects/_/buckets/${var.landing_bucket}/objects/synthetic/\")"
  }
}

# Allow BigQuery load jobs run by sa-ingest to read landing (objectAdmin covers it); sa-workflow needs nothing here.

# Terraform apply identity may act as the runtime accounts it attaches to jobs/workflows.
resource "google_service_account_iam_member" "cicd_act_as" {
  for_each           = google_service_account.this
  service_account_id = each.value.name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${var.cicd_apply_email}"
}
