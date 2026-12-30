"""Cloud Run job entrypoint: `dbt build --target bigquery` (sa-dbt, ADC / workload identity, no key files).

Reads the env Terraform sets (GCP_PROJECT, DATASET_SUFFIX, BQ_MAX_BYTES_BILLED, ENV) and passes the dataset suffix to dbt
as the `dataset_suffix` var. Exit code is dbt's, so a failing test fails the job (and the Workflow execution).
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


def main() -> int:
    cmd = command()
    print("INGEST_DATE=%s ENV=%s cmd=%s" % (os.environ.get("INGEST_DATE", ""), os.environ.get("ENV", ""), " ".join(cmd)), flush=True)
    return subprocess.call(cmd)


if __name__ == "__main__":
    sys.exit(main())
