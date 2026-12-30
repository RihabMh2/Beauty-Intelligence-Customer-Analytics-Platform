# --- Data Catalog taxonomy and policy tags (design §6) ---
resource "google_data_catalog_taxonomy" "pii" {
  project                = var.project_id
  region                 = var.region
  display_name           = "pii"
  description            = "Personal data classification for generated customers and pseudonymous reviewer keys."
  activated_policy_types = ["FINE_GRAINED_ACCESS_CONTROL"]
}

resource "google_data_catalog_policy_tag" "pii_direct" {
  taxonomy     = google_data_catalog_taxonomy.pii.id
  display_name = "pii_direct"
  description  = "Direct identifiers: e-mail, phone, address, name."
}

resource "google_data_catalog_policy_tag" "pii_pseudonymous" {
  taxonomy     = google_data_catalog_taxonomy.pii.id
  display_name = "pii_pseudonymous"
  description  = "Pseudonymous keys: reviewer_sk, hashed identifiers."
}

# Dynamic masking: members with only maskedReader see masked values, never raw data.
resource "google_bigquery_datapolicy_data_policy" "mask_direct" {
  project          = var.project_id
  location         = var.region
  data_policy_id   = "mask_pii_direct"
  policy_tag       = google_data_catalog_policy_tag.pii_direct.name
  data_policy_type = "DATA_MASKING_POLICY"

  data_masking_policy {
    predefined_expression = "DEFAULT_MASKING_VALUE"
  }
}

resource "google_bigquery_datapolicy_data_policy" "mask_pseudonymous" {
  project          = var.project_id
  location         = var.region
  data_policy_id   = "mask_pii_pseudonymous"
  policy_tag       = google_data_catalog_policy_tag.pii_pseudonymous.name
  data_policy_type = "DATA_MASKING_POLICY"

  data_masking_policy {
    predefined_expression = "SHA256"
  }
}

# Only the sa-dbt of each environment reads raw PII columns (to hash and transform them in silver).
resource "google_data_catalog_policy_tag_iam_member" "raw_readers" {
  for_each = {
    for p in setproduct(["direct", "pseudonymous"], keys(var.raw_pii_reader_emails)) : "${p[0]}|${p[1]}" => {
      tag = p[0] == "direct" ? google_data_catalog_policy_tag.pii_direct.name : google_data_catalog_policy_tag.pii_pseudonymous.name
      env = p[1]
    }
  }
  policy_tag = each.value.tag
  role       = "roles/datacatalog.categoryFineGrainedReader"
  member     = "serviceAccount:${var.raw_pii_reader_emails[each.value.env]}"
}

# Power BI sees masked values only if a masked column ever reaches a readable table.
resource "google_bigquery_datapolicy_data_policy_iam_member" "powerbi_masked" {
  for_each = {
    for p in setproduct(["direct", "pseudonymous"], keys(var.masked_reader_emails)) : "${p[0]}|${p[1]}" => {
      policy = p[0] == "direct" ? google_bigquery_datapolicy_data_policy.mask_direct.data_policy_id : google_bigquery_datapolicy_data_policy.mask_pseudonymous.data_policy_id
      env    = p[1]
    }
  }
  project        = var.project_id
  location       = var.region
  data_policy_id = each.value.policy
  role           = "roles/bigquerydatapolicy.maskedReader"
  member         = "serviceAccount:${var.masked_reader_emails[each.value.env]}"
}

# --- Secret placeholder per environment: reviewer hash salt. No version, therefore no value in code or state. ---
resource "google_secret_manager_secret" "reviewer_hash_salt" {
  for_each  = var.raw_pii_reader_emails
  project   = var.project_id
  secret_id = "reviewer-hash-salt-${each.key}"
  labels    = var.labels

  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }
}

resource "google_secret_manager_secret_iam_member" "salt_accessor" {
  for_each  = var.raw_pii_reader_emails
  project   = var.project_id
  secret_id = google_secret_manager_secret.reviewer_hash_salt[each.key].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${each.value}"
}

# --- BigQuery Data Access audit logs (project-wide, optional) ---
resource "google_project_iam_audit_config" "bigquery" {
  count   = var.enable_bigquery_data_access_audit ? 1 : 0
  project = var.project_id
  service = "bigquery.googleapis.com"

  audit_log_config {
    log_type = "DATA_READ"
  }
  audit_log_config {
    log_type = "DATA_WRITE"
  }
  audit_log_config {
    log_type = "ADMIN_READ"
  }
}
