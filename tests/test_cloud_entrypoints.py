import pytest

from dbt_build.job import command, salt_command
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


def test_salt_prestep_command_and_missing_salt():
    env = {"GCP_PROJECT": "p", "DATASET_SUFFIX": "_dev", "BIP_REVIEWER_SALT": "x" * 20}
    cmd = salt_command(env)
    assert cmd[1:] == ["-m", "ingestion.common.salt", "--target", "bigquery:p.private_dev", "--version", "1"]
    assert "x" * 20 not in " ".join(cmd)
    assert salt_command({**env, "PRIVATE_DATASET": "priv", "SALT_VERSION": "3"})[-3:] == ["bigquery:p.priv", "--version", "3"]
    with pytest.raises(SystemExit):
        salt_command({"GCP_PROJECT": "p"})
