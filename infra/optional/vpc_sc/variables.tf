variable "enabled" {
  description = "Create the perimeter."
  type        = bool
  default     = false
}

variable "env" {
  description = "Environment name."
  type        = string
}

variable "access_policy_id" {
  description = "Organization access policy id (numeric)."
  type        = string
  default     = ""
}

variable "project_number" {
  description = "Project number to protect."
  type        = string
  default     = ""
}

variable "dry_run" {
  description = "Dry-run (log only) mode. Switch to false only after reviewing violation logs."
  type        = bool
  default     = true
}

variable "restricted_services" {
  description = "Services inside the perimeter."
  type        = list(string)
  default     = ["bigquery.googleapis.com", "storage.googleapis.com"]
}
