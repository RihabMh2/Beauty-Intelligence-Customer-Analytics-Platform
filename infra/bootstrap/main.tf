# One-time bootstrap (run by a person with project owner rights): creates the versioned Terraform state bucket.
variable "project_id" {
  description = "Environment project."
  type        = string
}

variable "region" {
  description = "Bucket location."
  type        = string
  default     = "europe-west1"
}

terraform {
  required_version = ">= 1.9.0, < 2.0.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

resource "google_storage_bucket" "state" {
  project                     = var.project_id
  name                        = "${var.project_id}-tfstate"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }

  logging {
    log_bucket = google_storage_bucket.state_logs.name
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_storage_bucket" "state_logs" {
  #checkov:skip=CKV_GCP_62:This is the log sink bucket itself; logging it would be circular.
  project                     = var.project_id
  name                        = "${var.project_id}-tfstate-logs"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }
}
