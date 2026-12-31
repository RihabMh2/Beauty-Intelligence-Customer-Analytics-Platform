output "provider_resource_name" {
  description = "Full provider path used in the external_account credential audience."
  value       = "//iam.googleapis.com/${local.pool_path}/providers/${google_iam_workload_identity_pool_provider.ado.workload_identity_pool_provider_id}"
}

output "apply_service_account_email" {
  description = "Email of sa-cicd."
  value       = google_service_account.cicd["sa-cicd"].email
}

output "plan_service_account_email" {
  description = "Email of sa-cicd-plan."
  value       = google_service_account.cicd["sa-cicd-plan"].email
}
