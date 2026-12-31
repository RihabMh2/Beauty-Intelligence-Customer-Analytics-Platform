# One budget for the whole (single) project: 100 USD in total, decided by the user (design 02, "Décisions utilisateur").
# Created only when billing_account_id is supplied (git-ignored tfvars or pipeline secret variable, never committed).
resource "google_billing_budget" "this" {
  count           = var.billing_account_id == "" ? 0 : 1
  billing_account = var.billing_account_id
  display_name    = "bip-platform-total"

  budget_filter {
    projects = ["projects/${var.project_id}"]
  }

  amount {
    specified_amount {
      currency_code = var.currency_code
      units         = tostring(var.monthly_budget)
    }
  }

  dynamic "threshold_rules" {
    for_each = [0.5, 0.9, 1.0]
    content {
      threshold_percent = threshold_rules.value
    }
  }

  all_updates_rule {
    monitoring_notification_channels = var.notification_channel_ids
    disable_default_iam_recipients   = false
  }
}

# Custom BigQuery quotas: hard daily cap on bytes scanned (unit MiB), per project and per user.
resource "google_service_usage_consumer_quota_override" "project_daily" {
  project        = var.project_id
  provider       = google-beta
  service        = "bigquery.googleapis.com"
  metric         = urlencode("bigquery.googleapis.com/quota/query/usage")
  limit          = urlencode("/d/project")
  override_value = tostring(var.query_usage_per_day_mib)
  force          = true
}

resource "google_service_usage_consumer_quota_override" "user_daily" {
  project        = var.project_id
  provider       = google-beta
  service        = "bigquery.googleapis.com"
  metric         = urlencode("bigquery.googleapis.com/quota/query/usage")
  limit          = urlencode("/d/project/user")
  override_value = tostring(var.query_usage_per_user_per_day_mib)
  force          = true
}
