variable "project_id" {
  description = "GCP project id."
  type        = string
}

variable "billing_account_id" {
  description = "Billing account id. Empty skips the budget (needs billing permissions). Never commit it: use a git-ignored tfvars or a pipeline secret variable."
  type        = string
  default     = ""
  sensitive   = true
}

variable "monthly_budget" {
  description = "Total monthly budget for the whole project (dev + prod), whole units. User decision: 100."
  type        = number
  default     = 100
}

variable "currency_code" {
  description = "Budget currency; must match the billing account currency. The user states the budget in USD."
  type        = string
  default     = "USD"
}

variable "notification_channel_ids" {
  description = "Monitoring notification channels for budget alerts."
  type        = list(string)
}

variable "query_usage_per_day_mib" {
  description = "BigQuery query usage cap per day per project, MiB (1 TiB = 1048576)."
  type        = number
}

variable "query_usage_per_user_per_day_mib" {
  description = "BigQuery query usage cap per day per user, MiB."
  type        = number
}
