variable "project_id" {
  description = "The single existing GCP project (display name Customer-Analytics-Platform). Terraform never creates projects; supply the real project ID (not the display name). No default on purpose."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a real GCP project ID (6-30 chars, lowercase letters, digits, hyphens)."
  }
}

variable "environments" {
  description = "Environments deployed in the project. dev and prod are separated by dataset suffix and service accounts. No test environment (user decision, single project, 100 USD budget)."
  type        = set(string)
  default     = ["dev", "prod"]
  validation {
    condition     = alltrue([for e in var.environments : contains(["dev", "prod"], e)])
    error_message = "Allowed environments: dev, prod."
  }
}

variable "region" {
  description = "Region (assumption H1)."
  type        = string
  default     = "europe-west1"
}

variable "image_tag" {
  description = "Image tag for Cloud Run jobs."
  type        = string
  default     = "bootstrap"
}

variable "amazon_category" {
  description = "Amazon Reviews 2023 category ingested by ingest-amazon. User decision: All_Beauty in every environment (not Beauty_and_Personal_Care)."
  type        = string
  default     = "All_Beauty"
}

variable "synthetic_volume" {
  description = "Generator volume env vars per environment (proposed in the design, to be validated)."
  type        = map(map(string))
  default = {
    dev  = { CUSTOMERS = "2000", ORDERS = "20000", STORES = "5" }
    prod = { CUSTOMERS = "20000", ORDERS = "200000", STORES = "20" }
  }
}

variable "alert_emails" {
  description = "Alert distribution lists (team lists, not personal addresses)."
  type        = list(string)
}

variable "billing_account_id" {
  description = "Billing account id for the single 100 USD budget. Never commit it: git-ignored tfvars or pipeline secret variable (TF_VAR_billing_account_id). Empty skips the budget."
  type        = string
  default     = ""
  sensitive   = true
}

variable "monthly_budget" {
  description = "Total monthly budget of the whole project (dev + prod), in the billing currency. User decision: 100."
  type        = number
  default     = 100
}

variable "budget_currency" {
  description = "Currency of the budget; must equal the billing account currency (user states USD)."
  type        = string
  default     = "USD"
}

variable "query_usage_per_day_mib" {
  description = "BigQuery project daily scan cap (MiB). 262144 MiB = 0.25 TiB/day (estimate: <= ~1.6 USD/day at 6.25 USD/TiB on-demand list price)."
  type        = number
  default     = 262144
}

variable "query_usage_per_user_per_day_mib" {
  description = "BigQuery per-user daily scan cap (MiB)."
  type        = number
  default     = 131072
}

variable "bytes_billed_alert_threshold_bytes" {
  description = "Alert when billed bytes over 24 h exceed this value (default 128 GiB)."
  type        = number
  default     = 137438953472
}

variable "job_max_bytes_billed" {
  description = "maximum_bytes_billed per query job, per environment (bytes). Defaults: dev 10 GiB, prod 50 GiB."
  type        = map(number)
  default = {
    dev  = 10737418240
    prod = 53687091200
  }
}

variable "scheduler_paused" {
  description = "Scheduler paused per environment. dev is paused by default to avoid daily cost; prod runs once the first full run is validated."
  type        = map(bool)
  default = {
    dev  = true
    prod = false
  }
}

variable "enable_bigquery_data_access_audit" {
  description = "BigQuery Data Access audit logs (project-wide). Off by default: Logging volume counts against the 100 USD budget."
  type        = bool
  default     = false
}

variable "ado_organization_id" {
  description = "Azure DevOps organization GUID."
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
  description = "Azure DevOps service connection used by the apply stage."
  type        = string
  default     = "gcp-apply"
}

variable "ado_plan_service_connection" {
  description = "Azure DevOps service connection used by plan and drift."
  type        = string
  default     = "gcp-plan"
}
