resource "google_bigquery_dataset" "this" {
  for_each                   = var.datasets
  project                    = var.project_id
  dataset_id                 = each.key
  location                   = var.location
  description                = each.value.description
  delete_contents_on_destroy = false

  # Bronze: partitions expire after the retention period (design §6, 400 days).
  default_partition_expiration_ms = each.value.layer == "bronze" ? var.bronze_partition_expiration_days * 86400000 : null

  labels = merge(var.labels, {
    layer       = each.value.layer
    data_origin = each.value.data_origin
  })

  # Dataset access is granted with google_bigquery_dataset_iam_member (service_accounts module).
  lifecycle {
    ignore_changes = [access]
  }
}
