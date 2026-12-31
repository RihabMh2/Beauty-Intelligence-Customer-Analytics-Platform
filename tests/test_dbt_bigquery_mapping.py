"""ADR 05: with --target bigquery every relation resolves to the Terraform datasets. Offline (dbt parse, dummy ADC, no query)."""
import json
import os
import pathlib
import subprocess
import sys

import pytest

pytest.importorskip("dbt.adapters.bigquery")
ROOT = pathlib.Path(__file__).resolve().parents[1]
DBT = pathlib.Path(sys.executable).parent / "dbt"


def test_bigquery_datasets_are_the_terraform_ones(tmp_path):
    adc = tmp_path / "adc.json"
    adc.write_text('{"type":"authorized_user","client_id":"dummy","client_secret":"dummy","refresh_token":"dummy"}')
    env = {**os.environ, "GOOGLE_APPLICATION_CREDENTIALS": str(adc), "GCP_PROJECT": "dummy-project"}
    r = subprocess.run([str(DBT), "parse", "--target", "bigquery", "--profiles-dir", str(ROOT / "dbt"), "--project-dir", str(ROOT / "dbt"),
                        "--target-path", str(tmp_path / "t"), "--vars", "{dataset_suffix: _dev}"], env=env, capture_output=True, text=True)
    assert r.returncode == 0, r.stdout[-2000:]
    m = json.load(open(tmp_path / "t" / "manifest.json"))
    nodes = [n for n in list(m["nodes"].values()) + list(m["sources"].values()) if n["resource_type"] in ("model", "seed", "snapshot", "source")]
    assert {n["schema"] for n in nodes} == {
        "bronze_amazon_dev", "bronze_obf_dev", "bronze_synthetic_dev", "private_dev", "silver_amazon_dev", "silver_obf_dev",
        "silver_synthetic_dev", "gold_core_dev", "mart_bi_dev"}
