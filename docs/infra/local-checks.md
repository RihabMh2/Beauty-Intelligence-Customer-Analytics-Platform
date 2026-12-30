# Local check results (RIH-10)

Run on 2026-12-30 from the repo root, **no cloud credentials, no `terraform apply`/`plan`, no cloud or IAM change**.
Tools: terraform v1.17.3, tflint 0.66.0 (google ruleset 0.30.0), checkov 3.4.20. All four ran; none was skipped.
The pipeline pins terraform 1.9.8; local validation used 1.17.3. Both satisfy `required_version >= 1.9.0, < 2.0.0`. Provider lock file: google/google-beta 6.50.0.

Not run: `terraform plan` (needs the real project ID and credentials, and agents never plan against real infrastructure here). Reference cycles between modules (artifact_registry/governance <-> platform) are therefore only checked by `validate`, not by a plan graph.

```
$ terraform fmt -recursive -check -diff infra
exit=0

$ cd infra/environments/platform && terraform init -backend=false && terraform validate
Success! The configuration is valid.

exit=0

$ cd infra/bootstrap && terraform init -backend=false && terraform validate
Success! The configuration is valid.

exit=0

$ tflint --recursive --config infra/.tflint.hcl  (tflint 0.66.0, google ruleset 0.30.0)
exit=0

$ checkov --config-file infra/.checkov.yaml -d infra  (checkov 3.4.20, run from repo root)
terraform scan results:
Passed checks: 60, Failed checks: 0, Skipped checks: 3
exit=0
```

`tflint` printed no finding (exit 0). Checkov: 3 skips are the documented ones (CKV_GCP_81, CKV_GCP_84 in `infra/.checkov.yaml`; CKV_GCP_62 inline on the two log-sink buckets).

Secret scan: `grep` for billing-account-shaped ids (`XXXXXX-XXXXXX-XXXXXX`), `billing_account_id = "..."`, private keys, `AKIA`, `password =` over the repo (excluding `.git`, `.terraform`) returns nothing.
