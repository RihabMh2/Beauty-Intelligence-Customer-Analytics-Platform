variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "region" {
  description = "Cloud Run region."
  type        = string
}

variable "image_repository" {
  description = "Artifact Registry repository URL prefix; images are <repo>/<image>:<tag>."
  type        = string
}

variable "image_tag" {
  description = "Image tag to deploy (versioned release tag, never 'latest' in prod)."
  type        = string
}

variable "jobs" {
  description = "Cloud Run jobs keyed by name (carries the env suffix); image is the env-independent image name."
  type = map(object({
    image                 = string
    service_account_email = string
    cpu                   = string
    memory                = string
    timeout               = string
    max_retries           = number
    env                   = map(string)
    secret_env = optional(map(object({
      secret  = string
      version = optional(string, "latest")
    })), {})
  }))
}

variable "common_env" {
  description = "Non-secret env vars set on every job (project, buckets, datasets)."
  type        = map(string)
  default     = {}
}

variable "invoker_service_account_email" {
  description = "Service account allowed to execute the jobs (sa-workflow)."
  type        = string
}

variable "network" {
  description = "VPC network for Direct VPC egress (private Google access)."
  type        = string
  default     = "default"
}

variable "subnetwork" {
  description = "Subnetwork with Private Google Access enabled."
  type        = string
  default     = "default"
}

variable "deletion_protection" {
  description = "Cloud Run job deletion protection."
  type        = bool
  default     = true
}

variable "labels" {
  description = "Labels."
  type        = map(string)
}
