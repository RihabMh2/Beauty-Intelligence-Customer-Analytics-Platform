resource "google_monitoring_notification_channel" "email" {
  for_each     = toset(var.alert_emails)
  project      = var.project_id
  display_name = "bip alerts ${each.value}"
  type         = "email"
  labels = {
    email_address = each.value
  }
}

locals {
  channels = [for c in google_monitoring_notification_channel.email : c.id]
  docs     = "Owner: DataOps / Data Reliability. Runbook: ${var.runbook_url}"
}

resource "google_monitoring_alert_policy" "workflow_failed" {
  project               = var.project_id
  display_name          = "[bip] daily workflow execution failed"
  combiner              = "OR"
  notification_channels = local.channels
  user_labels           = var.labels

  conditions {
    display_name = "Workflow executions with status FAILED"
    condition_threshold {
      filter          = "resource.type=\"workflows.googleapis.com/Workflow\" AND metric.type=\"workflows.googleapis.com/finished_execution_count\" AND metric.label.status=\"FAILED\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
      trigger {
        count = 1
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "The daily workflow failed after retries. ${local.docs}#workflow-failed"
  }
}

resource "google_monitoring_alert_policy" "job_failed" {
  project               = var.project_id
  display_name          = "[bip] Cloud Run job execution failed"
  combiner              = "OR"
  notification_channels = local.channels
  user_labels           = var.labels

  conditions {
    display_name = "Cloud Run job executions with result failed"
    condition_threshold {
      filter          = "resource.type=\"cloud_run_job\" AND metric.type=\"run.googleapis.com/job/completed_execution_count\" AND metric.label.result=\"failed\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
        group_by_fields      = ["resource.label.job_name"]
      }
      trigger {
        count = 1
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "A Cloud Run job failed (job_name label). ${local.docs}#job-failed"
  }
}

# Freshness: no successful daily workflow execution for ~23.5 h (the maximum absence window).
# The 07:00 Europe/Paris SLO check itself belongs to the DRE alerting spec (T3); refine when it lands.
resource "google_monitoring_alert_policy" "freshness" {
  project               = var.project_id
  display_name          = "[bip] no successful daily run (freshness)"
  combiner              = "OR"
  notification_channels = local.channels
  user_labels           = var.labels

  conditions {
    display_name = "No SUCCEEDED workflow execution"
    condition_absent {
      filter   = "resource.type=\"workflows.googleapis.com/Workflow\" AND metric.type=\"workflows.googleapis.com/finished_execution_count\" AND metric.label.status=\"SUCCEEDED\""
      duration = "84600s"
      aggregations {
        alignment_period     = "3600s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
      trigger {
        count = 1
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "Marts may not be ready by 07:00 Europe/Paris. ${local.docs}#freshness"
  }
}

resource "google_monitoring_alert_policy" "bytes_billed" {
  project               = var.project_id
  display_name          = "[bip] abnormal BigQuery bytes billed"
  combiner              = "OR"
  notification_channels = local.channels
  user_labels           = var.labels

  conditions {
    display_name = "Bytes billed over 24 h above threshold"
    condition_threshold {
      filter          = "resource.type=\"bigquery_project\" AND metric.type=\"bigquery.googleapis.com/query/statement_scanned_bytes_billed\""
      comparison      = "COMPARISON_GT"
      threshold_value = var.bytes_billed_alert_threshold_bytes
      duration        = "0s"
      aggregations {
        alignment_period     = "86400s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
      trigger {
        count = 1
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "BigQuery scanned bytes billed is abnormal; check Power BI refreshes and dbt full-refresh runs. ${local.docs}#bytes-billed"
  }
}
