# Remote state in GCS. The bucket is created once by infra/bootstrap and passed at init (never hard-coded):
#   terraform init -backend-config="bucket=<state-bucket>"
terraform {
  backend "gcs" {
    prefix = "bip/platform"
  }
}
