"""Mini end-to-end on tiny fixtures: ingestion (HTTP) -> bronze -> generator -> dbt build (DuckDB).

Proves: re-run = no duplicates, quarantine of bad JSON, OBF upsert + deletion flag + SCD2 versioning,
barcode bridge, reviewer hash, dbt tests green.
"""
import functools, gzip, http.server, json, os, pathlib, shutil, subprocess, sys, threading, time

import duckdb
import pytest

from ingestion.amazon import job as amazon
from ingestion.obf import job as obf
from synthetic_gen import load_bronze
from synthetic_gen.generate import Params, generate, write
import pyarrow.parquet as pq

ROOT = pathlib.Path(__file__).resolve().parents[1]
DBT_BIN = pathlib.Path(sys.executable).parent / "dbt"


def gz(path, lines):
    path.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(path, "wt") as f:
        f.write("\n".join(lines) + "\n")


def setup_mirror(root):
    rev = lambda u, a, ts, r=5.0: json.dumps({"rating": r, "title": "t", "text": "hello", "asin": a, "parent_asin": a,
                                               "user_id": u, "timestamp": ts, "helpful_vote": 0, "verified_purchase": True})
    gz(root / "amazon/review_categories/Tiny.jsonl.gz",
       [rev("U1", "A1", 1588687728923), rev("U1", "A1", 1588687728923), rev("U2", "A1", 1588687728999, 4.0),
        rev("U3", "A2", 1588687729000, 3.0), "{not json"])
    items = [{"parent_asin": "A1", "title": "Match me", "main_category": "All Beauty", "store": "Nivea", "price": 10.0,
              "average_rating": 4.0, "rating_number": 10, "details": {"Brand": "NIVEA", "UPC": "0012345678905 999"}},
             {"parent_asin": "A2", "title": "No upc", "main_category": "All Beauty", "store": "Loreal", "price": None,
              "average_rating": 3.0, "rating_number": 5, "details": {}},
             {"parent_asin": "A3", "title": "Other", "main_category": "All Beauty", "store": "Zed", "price": 5.0,
              "average_rating": 3.0, "rating_number": 1, "details": {"UPC": "7777"}}]
    gz(root / "amazon/meta_categories/meta_Tiny.jsonl.gz", [json.dumps(i) for i in items])
    prod = lambda code, lm, name, brands="Nivea": json.dumps({"code": code, "last_modified_t": lm, "created_t": 1, "product_name": name,
                                                              "brands": brands, "categories_tags": ["en:creams"], "countries_tags": ["en:france"]})
    full = root / "obf/openbeautyfacts-products.jsonl.gz"
    gz(full, [prod("12345678905", 1700000000, "Cream v1"), prod("555", 1700000000, "To be deleted", "Other")])
    (root / "obf/delta").mkdir(parents=True, exist_ok=True)
    return full


@pytest.fixture(scope="module")
def server(tmp_path_factory):
    root = tmp_path_factory.mktemp("mirror")
    setup_mirror(root)
    h = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(root))
    h.log_message = lambda *a, **k: None
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), h)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    yield root, f"http://127.0.0.1:{srv.server_port}"
    srv.shutdown()


def q(db, sql):
    c = duckdb.connect(db, read_only=True)
    try:
        return c.execute(sql).fetchall()
    finally:
        c.close()


def dbt(*args, env):
    r = subprocess.run([str(DBT_BIN), *args, "--project-dir", str(ROOT / "dbt"), "--profiles-dir", str(ROOT / "dbt")],
                       env=env, capture_output=True, text=True)
    assert r.returncode == 0, r.stdout[-3000:] + r.stderr[-1500:]
    return r.stdout


def test_end_to_end(server, tmp_path):
    mirror, url = server
    db = str(tmp_path / "t.duckdb")
    landing = str(tmp_path / "landing")
    tgt = f"duckdb:{db}"

    # --- Amazon: load, then re-run => skipped, no duplicates, bad line quarantined
    r1 = amazon.run("Tiny", landing, tgt, "2026-01-01", f"{url}/amazon")
    assert r1["Tiny.jsonl.gz"][0] == "loaded" and r1["Tiny.jsonl.gz"][1].rows_quarantined == 1
    r2 = amazon.run("Tiny", landing, tgt, "2026-01-02", f"{url}/amazon")
    assert {v[0] for v in r2.values()} == {"skipped"}
    assert q(db, "select count(*) from bronze.amazon_reviews")[0][0] == 4
    assert q(db, "select count(*) from bronze._quarantine")[0][0] == 1
    assert (tmp_path / "landing/amazon/ingest_date=2026-01-01/Tiny.jsonl.gz").exists()

    # --- OBF: full load, rerun no-op; then a new full (product removed, mtime bumped) + delta (product updated)
    obf.run("full", landing, tgt, "2026-01-01", f"{url}/obf")
    assert obf.run("full", landing, tgt, "2026-01-01", f"{url}/obf")["openbeautyfacts-products.jsonl.gz"][0] == "skipped"
    assert q(db, "select count(*) from bronze.obf_products")[0][0] == 2

    # Prepare silver amazon -> products parquet -> generator -> bronze synthetic
    env = {**os.environ, "BIP_DUCKDB_PATH": db, "DBT_PROFILES_DIR": str(ROOT / "dbt"), "BIP_REVIEWER_SALT": "test-salt-0123456789abcdef"}
    env.pop("DBT_TARGET", None)
    subprocess.run(
        [sys.executable, "-m", "ingestion.common.salt", "--target", tgt], env=env, cwd=ROOT, check=True, capture_output=True)
    dbt("seed", env=env)
    dbt("run", "--select", "silver_amazon_item", env=env)
    c = duckdb.connect(db)
    c.execute(f"copy (select parent_asin, rating_number, price from silver.silver_amazon_item) to '{tmp_path}/p.parquet' (format parquet)")
    c.close()
    p = Params(seed=1, customers=50, orders=200, stores=3, catalog_size=3, assortment_per_store=3, promotions=3, inventory_days=3)
    write(generate(pq.read_table(f"{tmp_path}/p.parquet"), p), str(tmp_path / "gen"), p)
    load_bronze.load(str(tmp_path / "gen"), db)
    assert set(load_bronze.load(str(tmp_path / "gen"), db).values()) == {"skipped"}

    out1 = dbt("build", "--vars", "{quarantine_max_ratio: 0.5, volume_tolerance: 0.9}", env=env)
    assert "ERROR=0" in out1

    # --- mart_bi (the only layer Power BI reads): built, no individual-level columns, aggregated reviews, data_origin everywhere
    marts = {r[0] for r in q(db, "select table_name from information_schema.tables where table_schema='mart_bi'")}
    assert {"dim_date", "dim_brand", "dim_category", "dim_product", "dim_obf_product", "fct_obf_label_summary", "dim_store",
            "dim_promotion", "dim_customer_segment", "fct_sales_line", "fct_review_daily", "fct_inventory_daily",
            "fct_price_history", "fct_promo_exposure", "data_reliability"} <= marts
    cols = q(db, "select table_name, column_name from information_schema.columns where table_schema='mart_bi'")
    banned = {"reviewer_sk", "review_id", "user_id", "customer_id", "email", "phone", "birth_year", "home_store_id", "ingredients_text", "upc_raw"}
    assert [c for c in cols if c[1] in banned] == []
    assert {t for t in marts} == {t for t, c in cols if c == "data_origin"}
    assert q(db, "select sum(review_count) from mart_bi.fct_review_daily")[0][0] == 3
    assert q(db, "select has_obf_match from mart_bi.dim_product where parent_asin='A1'") == [(True,)]

    assert q(db, "select count(*) from gold.fct_review")[0][0] == 3          # 4 loaded rows, 1 exact duplicate removed
    assert q(db, "select count(*) from gold.fct_review where reviewer_sk in ('U1','U2','U3')")[0][0] == 0
    assert q(db, "select parent_asin, obf_code, match_confidence from gold.bridge_product_match") == [("A1", "12345678905", "high")]
    assert q(db, "select count(*) from silver.silver_obf_product where is_deleted")[0][0] == 0

    # second full export without product 555 + a delta updating the cream (newer last_modified_t)
    time.sleep(1.1)
    full = mirror / "obf/openbeautyfacts-products.jsonl.gz"
    gz(full, [json.dumps({"code": "12345678905", "last_modified_t": 1700000000, "created_t": 1, "product_name": "Cream v1",
                          "brands": "Nivea", "categories_tags": ["en:creams"]})])
    os.utime(full, (time.time() + 100, time.time() + 100))
    obf.run("full", landing, tgt, "2026-01-08", f"{url}/obf")
    dname = "openbeautyfacts_products_1_2.json.gz"
    gz(mirror / "obf/delta" / dname, [json.dumps({"code": "12345678905", "last_modified_t": 4000000000, "created_t": 1,
                                                  "product_name": "Cream v2", "brands": "Nivea", "categories_tags": ["en:creams"]})])
    (mirror / "obf/delta/index.txt").write_text(dname + "\n")
    obf.run("delta", landing, tgt, "2026-01-09", f"{url}/obf")
    assert obf.run("delta", landing, tgt, "2026-01-09", f"{url}/obf")[dname][0] == "skipped"

    dbt("build", "--vars", "{quarantine_max_ratio: 0.5, volume_tolerance: 0.9}", env=env)
    assert q(db, "select is_deleted from silver.silver_obf_product where code='555'") == [(True,)]
    assert q(db, "select count(*) from gold.dim_product_obf where code='555' and is_current")[0][0] == 0
    assert q(db, "select count(*) from gold.dim_product_obf where code='555' and valid_to is not null")[0][0] == 1
    assert q(db, "select product_name, is_current from gold.dim_product_obf where code='12345678905' order by valid_from") == [
        ("Cream v1", False), ("Cream v2", True)]                              # SCD2 history kept
    # idempotent dbt: rebuild changes nothing
    before = q(db, "select (select count(*) from gold.fct_order_line),(select count(*) from gold.dim_product_obf),(select count(*) from gold.fct_review)")
    dbt("build", "--vars", "{quarantine_max_ratio: 0.5, volume_tolerance: 0.9}", env=env)
    assert q(db, "select (select count(*) from gold.fct_order_line),(select count(*) from gold.dim_product_obf),(select count(*) from gold.fct_review)") == before
