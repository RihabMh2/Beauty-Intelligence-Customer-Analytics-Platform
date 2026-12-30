# Optional prod perimeter around BigQuery and Storage. Defaults to dry-run so that violations are
# logged but nothing is blocked; the CI runner and Power BI must be allowed via ingress policies first.
resource "google_access_context_manager_service_perimeter" "data" {
  count          = var.enabled ? 1 : 0
  parent         = "accessPolicies/${var.access_policy_id}"
  name           = "accessPolicies/${var.access_policy_id}/servicePerimeters/bip_${var.env}_data"
  title          = "bip_${var.env}_data"
  perimeter_type = "PERIMETER_TYPE_REGULAR"

  use_explicit_dry_run_spec = var.dry_run

  dynamic "spec" {
    for_each = var.dry_run ? [1] : []
    content {
      resources           = ["projects/${var.project_number}"]
      restricted_services = var.restricted_services
    }
  }

  dynamic "status" {
    for_each = var.dry_run ? [] : [1]
    content {
      resources           = ["projects/${var.project_number}"]
      restricted_services = var.restricted_services
    }
  }
}
