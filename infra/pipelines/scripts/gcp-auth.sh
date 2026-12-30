#!/usr/bin/env bash
# Builds an external_account credential config from the Azure DevOps OIDC token (no service account key).
# Usage: gcp-auth.sh <wif-provider-path> <service-account-email>; ID token comes from env ARM_OIDC_TOKEN
# (exposed by AzureCLI@2 with addSpnToEnvironment: true as $idToken). Writes only to the agent temp dir.
set -euo pipefail
provider="$1"; sa="$2"
dir="${AGENT_TEMPDIRECTORY:?}"
umask 077
printf '%s' "${ARM_OIDC_TOKEN:?}" > "$dir/ado-oidc-token"
cat > "$dir/gcp-credentials.json" <<JSON
{
  "type": "external_account",
  "audience": "${provider}",
  "subject_token_type": "urn:ietf:params:oauth:token-type:jwt",
  "token_url": "https://sts.googleapis.com/v1/token",
  "service_account_impersonation_url": "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${sa}:generateAccessToken",
  "credential_source": { "file": "${dir}/ado-oidc-token" }
}
JSON
echo "##vso[task.setvariable variable=GOOGLE_APPLICATION_CREDENTIALS]${dir}/gcp-credentials.json"
