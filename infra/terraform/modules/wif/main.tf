data "google_project" "this" {
  project_id = var.project_id
}

locals {
  issuer = "https://vstoken.dev.azure.com/${var.ado_organization_id}"
  # Azure DevOps service-connection subject: sc://<org>/<project>/<service connection name>
  subjects = {
    apply = "sc://${var.ado_organization_name}/${var.ado_project_name}/${var.ado_apply_service_connection}"
    plan  = "sc://${var.ado_organization_name}/${var.ado_project_name}/${var.ado_plan_service_connection}"
  }
  cicd_accounts = {
    "sa-cicd"      = "Terraform apply identity (impersonated through Workload Identity Federation)."
    "sa-cicd-plan" = "Terraform plan / drift identity, read-only."
  }
  pool_path = "projects/${data.google_project.this.number}/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.ado.workload_identity_pool_id}"
}

resource "google_iam_workload_identity_pool" "ado" {
  project                   = var.project_id
  workload_identity_pool_id = "azure-devops"
  display_name              = "Azure DevOps"
  description               = "Federation for Azure DevOps service connections; no service account keys."
}

resource "google_iam_workload_identity_pool_provider" "ado" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.ado.workload_identity_pool_id
  workload_identity_pool_provider_id = "ado-oidc"
  display_name                       = "Azure DevOps OIDC"

  attribute_mapping = {
    "google.subject" = "assertion.sub"
  }

  # Only the two exact service connections can authenticate (one pair for the single project).
  attribute_condition = "assertion.sub in ['${local.subjects.apply}', '${local.subjects.plan}']"

  oidc {
    issuer_uri        = local.issuer
    allowed_audiences = ["api://AzureADTokenExchange"]
  }
}

resource "google_service_account_iam_member" "apply" {
  service_account_id = google_service_account.cicd["sa-cicd"].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principal://iam.googleapis.com/${local.pool_path}/subject/${local.subjects.apply}"
}

resource "google_service_account_iam_member" "plan" {
  service_account_id = google_service_account.cicd["sa-cicd-plan"].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principal://iam.googleapis.com/${local.pool_path}/subject/${local.subjects.plan}"
}

# --- Shared CI/CD identities (one pair for the project; no keys). ---
resource "google_service_account" "cicd" {
  for_each     = local.cicd_accounts
  project      = var.project_id
  account_id   = each.key
  display_name = each.key
  description  = each.value
}

resource "google_project_iam_member" "cicd" {
  for_each = merge(
    { for r in var.cicd_apply_roles : "sa-cicd|${r}" => { sa = "sa-cicd", role = r } },
    { for r in var.cicd_plan_roles : "sa-cicd-plan|${r}" => { sa = "sa-cicd-plan", role = r } },
  )
  project = var.project_id
  role    = each.value.role
  member  = "serviceAccount:${google_service_account.cicd[each.value.sa].email}"
}
