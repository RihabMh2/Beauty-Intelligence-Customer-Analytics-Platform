"""Resolve job targets from the environment Terraform sets on the Cloud Run jobs (modules/platform common_env).

Explicit overrides win (LANDING_ROOT, BRONZE_TARGET); otherwise they are derived from GCP_PROJECT, LANDING_BUCKET and
DATASET_SUFFIX. With none of these set (local runs, tests) the local DuckDB/dir defaults apply.
"""
from __future__ import annotations

import os


def landing_root(env=os.environ) -> str:
    if env.get("LANDING_ROOT"):
        return env["LANDING_ROOT"]
    return f"gs://{env['LANDING_BUCKET']}" if env.get("LANDING_BUCKET") else "./landing"


def bronze_target(source: str, env=os.environ) -> str:
    """source: 'amazon' | 'obf' | 'synthetic' -> bigquery:<project>.bronze_<source><suffix> (or the local default)."""
    if env.get("BRONZE_TARGET"):
        return env["BRONZE_TARGET"]
    if env.get("GCP_PROJECT"):
        return f"bigquery:{env['GCP_PROJECT']}.bronze_{source}{env.get('DATASET_SUFFIX', '')}"
    return "duckdb:./bip.duckdb"
