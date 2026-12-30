variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "alert_emails" {
  description = "E-mail addresses for alerts (team distribution lists, not personal addresses)."
  type        = list(string)
}

variable "runbook_url" {
  description = "Base URL or repo path of the runbook (docs/infra/runbook-deploy-rollback.md)."
  type        = string
  default     = "docs/infra/runbook-deploy-rollback.md"
}

variable "bytes_billed_alert_threshold_bytes" {
  description = "Alert when billed bytes over 24 h exceed this value."
  type        = number
}

variable "labels" {
  description = "Labels (user_labels of the policies)."
  type        = map(string)
}
