"""Cloud Run job entrypoint: `dbt build --target bigquery` (sa-dbt, ADC / workload identity, no key files).

Reads the env Terraform sets (GCP_PROJECT, DATASET_SUFFIX, BQ_MAX_BYTES_BILLED, ENV) and passes the dataset suffix to dbt
as the `dataset_suffix` var. Exit code is dbt's, so a failing test fails the job (and the Workflow execution).
Before dbt: ingestion.common.salt writes BIP_REVIEWER_SALT into private<sfx>.reviewer_salt (PRIVATE_DATASET, SALT_VERSION optional).
Optional: DBT_SELECT (selector), INGEST_DATE (logged only).
"""
from __future__ import annotations

import json
import os
import subprocess
import sys


def command(env=os.environ) -> list[str]:
    if not env.get("GCP_PROJECT"):
        raise SystemExit("GCP_PROJECT is required (set by Terraform common_env)")
    cmd = ["dbt", "build", "--target", "bigquery", "--profiles-dir", "/app/dbt", "--project-dir", "/app/dbt",
           "--vars", json.dumps({"dataset_suffix": env.get("DATASET_SUFFIX", "")})]
    if env.get("DBT_SELECT"):
        cmd += ["--select", env["DBT_SELECT"]]
    return cmd


def salt_command(env=os.environ) -> list[str]:
    """Pre-step (ADR 05, Decision 2): write the reviewer salt (env BIP_REVIEWER_SALT, mounted from Secret Manager) into
    private<sfx>.reviewer_salt. Always runs (cheap, idempotent); the value is never printed."""
    if not env.get("BIP_REVIEWER_SALT"):
        raise SystemExit("BIP_REVIEWER_SALT is missing (mount secret reviewer-hash-salt-<env> on the dbt-build job)")
    dataset = env.get("PRIVATE_DATASET") or "private" + env.get("DATASET_SUFFIX", "")
    return [sys.executable, "-m", "ingestion.common.salt", "--target", "bigquery:%s.%s" % (env["GCP_PROJECT"], dataset),
            "--version", env.get("SALT_VERSION", "1")]


def main() -> int:
    cmd = command()
    salt = salt_command()
    print("salt pre-step: %s" % " ".join(salt), flush=True)
    rc = subprocess.call(salt)
    if rc:
        print("salt pre-step failed (exit %s); not running dbt" % rc, flush=True)
        return rc
    print("INGEST_DATE=%s ENV=%s cmd=%s" % (os.environ.get("INGEST_DATE", ""), os.environ.get("ENV", ""), " ".join(cmd)), flush=True)
    return subprocess.call(cmd)


if __name__ == "__main__":
    sys.exit(main())
