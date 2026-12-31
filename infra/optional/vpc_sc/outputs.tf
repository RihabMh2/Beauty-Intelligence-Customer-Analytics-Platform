output "perimeter_name" {
  description = "Perimeter name when enabled."
  value       = try(google_access_context_manager_service_perimeter.data[0].name, null)
}
