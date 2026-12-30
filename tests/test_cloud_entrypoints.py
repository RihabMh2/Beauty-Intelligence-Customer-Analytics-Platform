from dbt_build.job import command
from ingestion.common.runtime import bronze_target, landing_root
from synthetic_gen.cloud_job import params


def test_targets_from_terraform_env():
    env = {"GCP_PROJECT": "p", "LANDING_BUCKET": "dev-bip-landing", "DATASET_SUFFIX": "_dev"}
    assert landing_root(env) == "gs://dev-bip-landing"
    assert bronze_target("amazon", env) == "bigquery:p.bronze_amazon_dev"
    assert bronze_target("obf", {**env, "BRONZE_TARGET": "duckdb:x"}) == "duckdb:x"
    assert bronze_target("obf", {}) == "duckdb:./bip.duckdb" and landing_root({}) == "./landing"


def test_dbt_command_and_volume():
    cmd = command({"GCP_PROJECT": "p", "DATASET_SUFFIX": "_dev"})
    assert cmd[:4] == ["dbt", "build", "--target", "bigquery"] and '"_dev"' in cmd[-1]
    p = params({"CUSTOMERS": "2000", "ORDERS": "20000", "STORES": "5"})
    assert (p.customers, p.orders, p.stores, p.seed) == (2000, 20000, 5, 42)
