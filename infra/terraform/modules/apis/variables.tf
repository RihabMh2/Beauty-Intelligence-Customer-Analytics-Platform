variable "project_id" {
  description = "GCP project id of the environment."
  type        = string
}

variable "apis" {
  description = "Google APIs to enable."
  type        = list(string)
}
