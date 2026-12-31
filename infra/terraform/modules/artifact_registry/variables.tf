variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "region" {
  description = "Repository location."
  type        = string
}

variable "repository_id" {
  description = "Repository id."
  type        = string
  default     = "bip"
}

variable "reader_service_accounts" {
  description = "Service account emails allowed to pull images, keyed by a static name (keys must be known at plan time)."
  type        = map(string)
  default     = {}
}

variable "labels" {
  description = "Labels."
  type        = map(string)
}
