import pathlib

import yaml

DBT = pathlib.Path(__file__).resolve().parents[1] / "dbt" / "models"
PII = {"user_id", "email", "phone", "review_text", "review_title", "reviewer_sk", "birth_year"}


def test_every_pii_column_has_policy_tag():
    missing = []
    for f in DBT.rglob("schema.yml"):
        for m in yaml.safe_load(f.read_text()).get("models", []):
            declared = {c["name"]: c for c in m.get("columns", [])}
            for name, c in declared.items():
                if name in PII and (c.get("meta") or {}).get("policy_tag") not in {"pii_direct", "pii_pseudonymous"}:
                    missing.append((m["name"], name))
    assert not missing, missing


def test_no_secret_or_salt_in_repo_sql():
    root = DBT.parent
    for f in [x for x in list(root.rglob("*.sql")) + list(root.rglob("*.yml")) if "target" not in x.parts and x.is_file()]:
        txt = f.read_text()
        assert "BIP_REVIEWER_SALT" not in txt, f
