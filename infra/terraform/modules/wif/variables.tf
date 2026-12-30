variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "ado_organization_id" {
  description = "Azure DevOps organization GUID (issuer: https://vstoken.dev.azure.com/<id>)."
  type        = string
}

variable "ado_organization_name" {
  description = "Azure DevOps organization name."
  type        = string
}

variable "ado_project_name" {
  description = "Azure DevOps project name."
  type        = string
}

variable "ado_apply_service_connection" {
  description = "Name of the service connection used by the apply stage."
  type        = string
}

variable "ado_plan_service_connection" {
  description = "Name of the service connection used by plan / drift jobs."
  type        = string
}

variable "cicd_apply_roles" {
  description = "Project roles granted to sa-cicd. Broad by nature (it creates IAM); only reachable through the approved pipeline stage."
  type        = list(string)
  default = [
    "roles/serviceusage.serviceUsageAdmin",
    "roles/bigquery.admin",
    "roles/storage.admin",
    "roles/run.admin",
    "roles/workflows.admin",
    "roles/cloudscheduler.admin",
    "roles/artifactregistry.admin",
    "roles/secretmanager.admin",
    "roles/monitoring.admin",
    "roles/logging.admin",
    "roles/datacatalog.admin",
    "roles/iam.serviceAccountAdmin",
    "roles/iam.workloadIdentityPoolAdmin",
    "roles/resourcemanager.projectIamAdmin",
  ]
}

variable "cicd_plan_roles" {
  description = "Read-only project roles granted to sa-cicd-plan."
  type        = list(string)
  default = [
    "roles/viewer",
    "roles/iam.securityReviewer",
    "roles/secretmanager.viewer",
    "roles/bigquery.metadataViewer",
  ]
}
