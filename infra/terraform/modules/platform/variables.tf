variable "env" {
  description = "Environment name (dev or prod). One project holds both: the name becomes a suffix on datasets, accounts, jobs, workflow and scheduler."
  type        = string
  validation {
    condition     = contains(["dev", "prod"], var.env)
    error_message = "env must be dev or prod."
  }
}

variable "project_id" {
  description = "The single existing GCP project (display name Customer-Analytics-Platform). Created outside Terraform."
  type        = string
}

variable "region" {
  description = "Region for regional resources (assumption H1: europe-west1)."
  type        = string
  default     = "europe-west1"
}

variable "bq_location" {
  description = "BigQuery location (EU multi-region keeps data in the EU)."
  type        = string
  default     = "EU"
}

variable "landing_bucket_name" {
  description = "Override of the landing bucket name; default <env>-bip-landing. Bucket names are global, override if taken."
  type        = string
  default     = null
}

variable "retention_days" {
  description = "Bronze/landing retention in days (design: 400)."
  type        = number
  default     = 400
}

variable "image_repository" {
  description = "Artifact Registry repository URL prefix (from the shared artifact_registry module)."
  type        = string
}

variable "image_tag" {
  description = "Image tag deployed to the jobs."
  type        = string
  default     = "bootstrap"
}

variable "amazon_category" {
  description = "Amazon Reviews 2023 category. User decision: All_Beauty in every environment."
  type        = string
  default     = "All_Beauty"
}

variable "synthetic_volume" {
  description = "Generator volume parameters as env vars (defaults proposed in design, to be validated)."
  type        = map(string)
}

variable "schedule" {
  description = "Cron (Europe/Paris) for the daily run."
  type        = string
  default     = "0 5 * * *"
}

variable "scheduler_paused" {
  description = "Create the scheduler paused."
  type        = bool
  default     = false
}

variable "job_max_bytes_billed" {
  description = "maximum_bytes_billed applied by dbt/ingestion query jobs (bytes)."
  type        = number
}

variable "salt_secret_id" {
  description = "Secret id of this environment's reviewer hash salt (created by the governance module)."
  type        = string
}

variable "cicd_apply_email" {
  description = "Email of the shared apply identity (sa-cicd)."
  type        = string
}
