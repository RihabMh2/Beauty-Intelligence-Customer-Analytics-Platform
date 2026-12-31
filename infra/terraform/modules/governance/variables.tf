variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "region" {
  description = "Region for taxonomy, data policies and secret replica."
  type        = string
}

variable "raw_pii_reader_emails" {
  description = "Per environment (dev, prod): the sa-dbt allowed to read raw PII columns and its salt secret. Keys must be known at plan time."
  type        = map(string)
}

variable "masked_reader_emails" {
  description = "Per environment: the sa-powerbi that sees masked values only. Keys must be known at plan time."
  type        = map(string)
}

variable "enable_bigquery_data_access_audit" {
  description = "Enable BigQuery Data Access audit logs (project-wide; off by default, it adds Logging volume)."
  type        = bool
  default     = false
}

variable "labels" {
  description = "Labels."
  type        = map(string)
}
