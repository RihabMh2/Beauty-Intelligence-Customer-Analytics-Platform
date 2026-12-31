output "service_account_emails" {
  description = "Runtime service account emails per environment."
  value       = { for e, m in module.env : e => m.service_account_emails }
}

output "dataset_ids" {
  description = "Dataset ids per environment."
  value       = { for e, m in module.env : e => m.dataset_ids }
}

output "wif_provider" {
  description = "Workload identity provider path for the pipeline credential config."
  value       = module.wif.provider_resource_name
}

output "ci_service_accounts" {
  description = "Shared CI identities."
  value = {
    apply = module.wif.apply_service_account_email
    plan  = module.wif.plan_service_account_email
  }
}

output "image_repository" {
  description = "Artifact Registry URL prefix."
  value       = module.artifact_registry.repository_url
}

output "budget_enabled" {
  description = "Whether the 100 USD budget is managed (needs billing_account_id)."
  value       = module.cost_controls.budget_enabled
}
