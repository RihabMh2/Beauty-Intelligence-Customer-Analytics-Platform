resource "google_workflows_workflow" "daily" {
  project         = var.project_id
  name            = "bip-daily-${var.env}"
  region          = var.region
  description     = "Daily pipeline: ingest OBF + synthetic generation, then dbt build. Replayable via ingest_date."
  service_account = var.workflow_service_account_id
  labels          = var.labels

  user_env_vars = {
    PROJECT_ID = var.project_id
    REGION     = var.region
    JOB_SUFFIX = "-${var.env}"
  }

  source_contents = file("${path.module}/daily.yaml")
}

resource "google_cloud_scheduler_job" "daily" {
  project          = var.project_id
  region           = var.region
  name             = "bip-daily-${var.env}"
  description      = "Triggers the daily workflow so marts are ready before 07:00 Europe/Paris."
  schedule         = var.schedule
  time_zone        = "Europe/Paris"
  attempt_deadline = "180s"
  paused           = var.paused

  retry_config {
    retry_count = 3
  }

  http_target {
    http_method = "POST"
    uri         = "https://workflowexecutions.googleapis.com/v1/projects/${var.project_id}/locations/${var.region}/workflows/${google_workflows_workflow.daily.name}/executions"
    # Empty argument: the workflow derives ingest_date (today, Europe/Paris) itself.
    body = base64encode(jsonencode({ argument = jsonencode({}) }))
    headers = {
      "Content-Type" = "application/json"
    }

    oauth_token {
      service_account_email = var.workflow_service_account_email
    }
  }
}

resource "google_project_iam_member" "workflow_invoker" {
  project = var.project_id
  role    = "roles/workflows.invoker"
  member  = "serviceAccount:${var.workflow_service_account_email}"
}
