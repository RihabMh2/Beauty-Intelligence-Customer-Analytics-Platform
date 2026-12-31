variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "region" {
  description = "Region of the workflow and scheduler."
  type        = string
}

variable "env" {
  description = "Environment (dev or prod); suffix of the workflow, scheduler job and Cloud Run job names."
  type        = string
}

variable "workflow_service_account_id" {
  description = "Resource id/name of sa-workflow."
  type        = string
}

variable "workflow_service_account_email" {
  description = "Email of sa-workflow."
  type        = string
}

variable "schedule" {
  description = "Cron schedule in Europe/Paris time. 05:00 leaves two hours before the 07:00 deadline."
  type        = string
  default     = "0 5 * * *"
}

variable "paused" {
  description = "Create the scheduler job paused (use in dev to avoid daily cost)."
  type        = bool
  default     = false
}

variable "labels" {
  description = "Labels."
  type        = map(string)
}
