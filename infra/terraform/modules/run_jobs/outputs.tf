output "job_names" {
  description = "Cloud Run job names."
  value       = [for j in google_cloud_run_v2_job.this : j.name]
}
