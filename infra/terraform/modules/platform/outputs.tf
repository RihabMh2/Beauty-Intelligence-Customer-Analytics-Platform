output "service_account_emails" {
  description = "Runtime service account emails of this environment, keyed by base name."
  value       = module.service_accounts.emails
}

output "landing_bucket" {
  description = "Landing bucket."
  value       = module.storage.landing_bucket
}

output "dataset_ids" {
  description = "Dataset ids of this environment (suffix _dev/_prod)."
  value       = keys(module.bigquery.dataset_ids)
}
