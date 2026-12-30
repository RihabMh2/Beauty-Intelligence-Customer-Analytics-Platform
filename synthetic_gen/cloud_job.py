"""Cloud Run job entrypoint for synthetic-gen (sa-generator). NOT run against GCP in tests (no cloud access).

Flow: read products from silver_amazon<sfx>.silver_amazon_item -> generate (deterministic, SEED) -> Parquet to
gs://<LANDING_BUCKET>/synthetic/ingest_date=<d>/ -> load into bronze_synthetic<sfx>.syn_<table> (append), idempotent
on the generator manifest sha256 via bronze_synthetic<sfx>._ingest_ledger.
Env (Terraform): GCP_PROJECT, LANDING_BUCKET, DATASET_SUFFIX, BQ_LOCATION; volume: CUSTOMERS, ORDERS, STORES; SEED optional;
INGEST_DATE from the Workflow.
"""
from __future__ import annotations

import os
import tempfile
from datetime import date, datetime, timezone

from ingestion.common.landing import landing_uri, put
from ingestion.common.runtime import landing_root
from synthetic_gen import generate as gen


def params(env=os.environ) -> gen.Params:
    kw = {}
    for k, env_k in (("customers", "CUSTOMERS"), ("orders", "ORDERS"), ("stores", "STORES"), ("seed", "SEED")):
        if env.get(env_k):
            kw[k] = int(env[env_k])
    return gen.Params(**kw)


def main(env=os.environ) -> dict:
    from google.cloud import bigquery

    project, sfx = env["GCP_PROJECT"], env.get("DATASET_SUFFIX", "")
    loc = env.get("BQ_LOCATION", "europe-west1")
    ingest_date = env.get("INGEST_DATE", date.today().isoformat())
    bq = bigquery.Client(project=project, location=loc)
    products = bq.query(f"SELECT parent_asin, rating_number, price FROM `{project}.silver_amazon{sfx}.silver_amazon_item`",
                        job_config=bigquery.QueryJobConfig(maximum_bytes_billed=int(env.get("BQ_MAX_BYTES_BILLED", 53687091200)))
                        ).to_arrow()
    ds = f"{project}.bronze_synthetic{sfx}"
    bq.query(f"""CREATE TABLE IF NOT EXISTS `{ds}._ingest_ledger`(source_system STRING, source_file STRING, sha256 STRING,
                 rows_loaded INT64, ingest_date DATE, table_name STRING, loaded_at TIMESTAMP)""").result()
    out, now = {}, datetime.now(timezone.utc)
    with tempfile.TemporaryDirectory() as tmp:
        man = gen.write(gen.generate(products, params(env)), tmp, params(env))
        for name, info in man["tables"].items():
            key = f"{name}.parquet@{info['sha256'][:16]}"
            seen = list(bq.query("SELECT COUNT(*) c FROM `%s._ingest_ledger` WHERE source_system='synthetic_generator' AND source_file=@f" % ds,
                                 job_config=bigquery.QueryJobConfig(query_parameters=[bigquery.ScalarQueryParameter("f", "STRING", key)])).result())[0].c
            if seen:
                out[name] = "skipped"
                continue
            uri = put(os.path.join(tmp, f"{name}.parquet"), landing_uri(landing_root(env), "synthetic", ingest_date, f"{name}.parquet"))
            bq.load_table_from_uri(uri, f"{ds}.syn_{name}", job_config=bigquery.LoadJobConfig(
                source_format=bigquery.SourceFormat.PARQUET, write_disposition="WRITE_APPEND",
                schema_update_options=[bigquery.SchemaUpdateOption.ALLOW_FIELD_ADDITION])).result()
            bq.query(f"INSERT INTO `{ds}._ingest_ledger` VALUES ('synthetic_generator',@f,@s,@n,DATE '{ingest_date}',@t,CURRENT_TIMESTAMP())",
                     job_config=bigquery.QueryJobConfig(query_parameters=[
                         bigquery.ScalarQueryParameter("f", "STRING", key), bigquery.ScalarQueryParameter("s", "STRING", info["sha256"]),
                         bigquery.ScalarQueryParameter("n", "INT64", info["rows"]), bigquery.ScalarQueryParameter("t", "STRING", f"syn_{name}")])).result()
            out[name] = info["rows"]
    print(out)
    return out


if __name__ == "__main__":
    main()
