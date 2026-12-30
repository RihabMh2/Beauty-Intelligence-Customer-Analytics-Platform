output "landing_bucket" {
  description = "Landing bucket name."
  value       = google_storage_bucket.landing.name
}
