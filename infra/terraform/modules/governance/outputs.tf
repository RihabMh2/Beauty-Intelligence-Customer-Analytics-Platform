output "policy_tag_ids" {
  description = "Policy tag resource names, for column schemas in dbt."
  value = {
    pii_direct       = google_data_catalog_policy_tag.pii_direct.name
    pii_pseudonymous = google_data_catalog_policy_tag.pii_pseudonymous.name
  }
}

output "salt_secret_ids" {
  description = "Secret id of the reviewer hash salt per environment (value added out of band)."
  value       = { for k, v in google_secret_manager_secret.reviewer_hash_salt : k => v.secret_id }
}
