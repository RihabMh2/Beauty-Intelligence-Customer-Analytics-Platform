"""Write the reviewer-hash salt from the environment into a restricted table (private.reviewer_salt).

The salt comes from Secret Manager (mounted as env var BIP_REVIEWER_SALT on the Cloud Run Job) - it is never in
code, dbt SQL text, logs or compiled artefacts. dbt joins the single-row table instead of inlining the value.

  BIP_REVIEWER_SALT=... python -m ingestion.common.salt --target duckdb:/tmp/bip.duckdb --version 1
"""
from __future__ import annotations

import argparse
import os


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", required=True)
    ap.add_argument("--version", type=int, default=1)
    a = ap.parse_args(argv)
    salt = os.environ.get("BIP_REVIEWER_SALT")
    if not salt or len(salt) < 16:
        raise SystemExit("BIP_REVIEWER_SALT missing or shorter than 16 chars (inject it from Secret Manager)")
    kind, _, rest = a.target.partition(":")
    if kind == "duckdb":
        import duckdb

        con = duckdb.connect(rest)
        con.execute("CREATE SCHEMA IF NOT EXISTS private")
        con.execute("CREATE TABLE IF NOT EXISTS private.reviewer_salt(salt_version INTEGER, salt VARCHAR)")
        con.execute("DELETE FROM private.reviewer_salt")
        con.execute("INSERT INTO private.reviewer_salt VALUES (?, ?)", [a.version, salt])
    elif kind == "bigquery":
        from google.cloud import bigquery  # NOT exercised locally

        project, _, dataset = rest.partition(".")
        c = bigquery.Client(project=project, location=os.environ.get("BQ_LOCATION", "EU"))
        c.query(f"CREATE TABLE IF NOT EXISTS `{project}.{dataset or 'private'}.reviewer_salt`(salt_version INT64, salt STRING)").result()
        c.query(f"DELETE FROM `{project}.{dataset or 'private'}.reviewer_salt` WHERE TRUE").result()
        c.query(f"INSERT INTO `{project}.{dataset or 'private'}.reviewer_salt` VALUES (@v, @s)",
                job_config=bigquery.QueryJobConfig(query_parameters=[
                    bigquery.ScalarQueryParameter("v", "INT64", a.version),
                    bigquery.ScalarQueryParameter("s", "STRING", salt)])).result()
    else:
        raise SystemExit("unknown target")
    print("reviewer salt stored (value not printed)")


if __name__ == "__main__":
    main()
