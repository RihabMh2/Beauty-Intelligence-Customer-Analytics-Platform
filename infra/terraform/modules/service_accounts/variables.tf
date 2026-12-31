variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "datasets" {
  description = "Map of dataset id to layer (bronze, silver, gold, mart, private)."
  type        = map(string)
}

variable "landing_bucket" {
  description = "Landing bucket name."
  type        = string
}

variable "generator_read_datasets" {
  description = "Datasets sa-generator may read (silver Amazon products for referential coherence)."
  type        = list(string)
  default     = ["silver_amazon"]
}

variable "env" {
  description = "Environment (dev or prod). Suffix of every account id; dev and prod share one project."
  type        = string
  validation {
    condition     = contains(["dev", "prod"], var.env)
    error_message = "env must be dev or prod."
  }
}

variable "cicd_apply_email" {
  description = "Email of the shared Terraform apply identity (sa-cicd), allowed to act as the runtime accounts."
  type        = string
}
