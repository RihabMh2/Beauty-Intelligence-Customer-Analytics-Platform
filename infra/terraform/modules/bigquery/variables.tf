variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "location" {
  description = "BigQuery dataset location (EU data residency)."
  type        = string
}

variable "datasets" {
  description = "Datasets keyed by dataset id."
  type = map(object({
    layer       = string
    data_origin = string
    description = string
  }))
  validation {
    condition     = alltrue([for k, v in var.datasets : contains(["bronze", "silver", "gold", "mart", "private"], v.layer)])
    error_message = "layer must be one of bronze, silver, gold, mart, private."
  }
}

variable "bronze_partition_expiration_days" {
  description = "Partition expiration for bronze datasets, in days."
  type        = number
  default     = 400
}

variable "labels" {
  description = "Base labels (env, domain)."
  type        = map(string)
}
