resource "google_cloud_run_v2_job" "this" {
  for_each            = var.jobs
  project             = var.project_id
  name                = each.key
  location            = var.region
  deletion_protection = var.deletion_protection
  labels              = merge(var.labels, { job = each.key })

  template {
    task_count  = 1
    parallelism = 1

    template {
      service_account = each.value.service_account_email
      max_retries     = each.value.max_retries
      timeout         = each.value.timeout

      containers {
        image = "${var.image_repository}/${each.value.image}:${var.image_tag}"

        resources {
          limits = {
            cpu    = each.value.cpu
            memory = each.value.memory
          }
        }

        dynamic "env" {
          for_each = merge(var.common_env, each.value.env)
          content {
            name  = env.key
            value = env.value
          }
        }

        dynamic "env" {
          for_each = each.value.secret_env
          content {
            name = env.key
            value_source {
              secret_key_ref {
                secret  = env.value.secret
                version = env.value.version
              }
            }
          }
        }
      }

      vpc_access {
        # PRIVATE_RANGES_ONLY: the default VPC has no Cloud NAT / Private Google Access, so ALL_TRAFFIC left jobs without
        # internet or BigQuery access (found on first dev run). Public traffic uses Cloud Run default egress.
        egress = "PRIVATE_RANGES_ONLY"
        network_interfaces {
          network    = var.network
          subnetwork = var.subnetwork
        }
      }
    }
  }

  lifecycle {
    # The application pipeline deploys new image tags; Terraform owns the shape of the job.
    ignore_changes = [client, client_version]
  }
}

resource "google_cloud_run_v2_job_iam_member" "invoker" {
  for_each = var.jobs
  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_job.this[each.key].name
  role     = "roles/run.jobsExecutorWithOverrides"
  member   = "serviceAccount:${var.invoker_service_account_email}"
}
