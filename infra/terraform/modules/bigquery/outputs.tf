output "dataset_ids" {
  description = "Map of dataset id to layer."
  value       = { for k, v in google_bigquery_dataset.this : k => var.datasets[k].layer }
}
