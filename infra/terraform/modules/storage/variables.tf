variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "bucket_name" {
  description = "Landing bucket name, e.g. <env>-bip-landing (globally unique)."
  type        = string
}

variable "region" {
  description = "Bucket location."
  type        = string
}

variable "nearline_after_days" {
  description = "Age in days after which objects move to Nearline."
  type        = number
  default     = 30
}

variable "retention_days" {
  description = "Age in days after which landing objects are deleted (design: 400)."
  type        = number
  default     = 400
}

variable "labels" {
  description = "Labels (env, domain, data_origin)."
  type        = map(string)
}
