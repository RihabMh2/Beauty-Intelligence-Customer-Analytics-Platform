import hashlib, json

import pyarrow as pa
import pyarrow.compute as pc
import pytest

from synthetic_gen.generate import GENERATOR_VERSION, Params, generate, write

PRODUCTS = pa.table({
    "parent_asin": [f"B{i:09d}" for i in range(300)],
    "rating_number": pa.array([300 - i for i in range(300)], pa.int64()),
    "price": pa.array([None if i % 3 else 9.99 + i for i in range(300)], pa.float64()),
})
SMALL = dict(customers=200, orders=1500, stores=5, catalog_size=100, assortment_per_store=40, promotions=8, inventory_days=5)


def _hashes(tmp_path, seed, **kw):
    p = Params(seed=seed, **{**SMALL, **kw})
    m = write(generate(PRODUCTS, p), str(tmp_path), p)
    return {k: v["sha256"] for k, v in m["tables"].items()}


def test_same_seed_identical_output(tmp_path):
    assert _hashes(tmp_path / "a", 7) == _hashes(tmp_path / "b", 7)
    assert (tmp_path / "a" / "_manifest.json").read_bytes() == (tmp_path / "b" / "_manifest.json").read_bytes()


def test_different_seed_differs(tmp_path):
    assert _hashes(tmp_path / "a", 7)["orders"] != _hashes(tmp_path / "b", 8)["orders"]


def test_provenance_columns_on_every_table():
    t = generate(PRODUCTS, Params(seed=3, **SMALL))
    assert len(t) == 8
    for name, tab in t.items():
        assert set(pc.unique(tab["_source_system"]).to_pylist()) == {"synthetic_generator"}, name
        assert pc.unique(tab["_generator_version"]).to_pylist() == [GENERATOR_VERSION]
        assert pc.unique(tab["_seed"]).to_pylist() == [3]


def test_referential_integrity_and_totals():
    t = generate(PRODUCTS, Params(seed=3, **SMALL))
    assert set(t["order_items"]["parent_asin"].to_pylist()) <= set(PRODUCTS["parent_asin"].to_pylist())
    assert set(t["orders"]["customer_id"].to_pylist()) <= set(t["customers"]["customer_id"].to_pylist())
    assert set(t["orders"]["store_id"].to_pylist()) <= set(t["stores"]["store_id"].to_pylist())
    li = t["order_items"].group_by("order_id").aggregate([("net_amount", "sum")])
    o = t["orders"].join(li, "order_id")
    assert o.num_rows == t["orders"].num_rows
    assert pc.max(pc.abs(pc.subtract(o["order_total"], o["net_amount_sum"]))).as_py() < 0.011


def test_no_real_identity_material():
    t = generate(PRODUCTS, Params(seed=3, **SMALL))
    assert all(e.endswith("@example.invalid") for e in t["customers"]["email"].to_pylist())
    assert "user_id" not in t["customers"].column_names and "user_id" not in t["orders"].column_names
