output "emails" {
  description = "Service account emails keyed by base name (sa-dbt, ...); the real account id has the env suffix."
  value       = { for k, v in google_service_account.this : k => v.email }
}

output "names" {
  description = "Service account resource names keyed by base name."
  value       = { for k, v in google_service_account.this : k => v.name }
}
