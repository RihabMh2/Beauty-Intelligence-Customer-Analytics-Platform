output "budget_enabled" {
  description = "Whether a billing budget is managed."
  value       = nonsensitive(var.billing_account_id != "")
}
