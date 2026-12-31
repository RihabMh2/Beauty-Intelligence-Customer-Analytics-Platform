output "notification_channel_ids" {
  description = "Notification channel ids, reused by budgets."
  value       = [for c in google_monitoring_notification_channel.email : c.id]
}
