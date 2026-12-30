"""Cloud Run Job: Amazon Reviews 2023 -> GCS landing -> bronze.

  python -m ingestion.amazon.job --category All_Beauty --landing gs://dev-bip-landing --target bigquery:PROJECT.bronze
  python -m ingestion.amazon.job --category All_Beauty --landing /tmp/landing --target duckdb:/tmp/bip.duckdb   # local

Category is a parameter. Decision (user): All_Beauty in EVERY environment (dev, test and prod);
Beauty_and_Personal_Care (23.9 M reviews) is out of scope unless the decision changes. Static snapshot -> one-shot
and idempotent on file name + Last-Modified.
"""
from __future__ import annotations

import argparse
import logging
import os
import re
from datetime import date

from ..common.pipeline import ingest_remote_file
from ..common.sinks import Key, TableSpec, make_sink

BASE_URL = "https://mcauleylab.ucsd.edu/public_datasets/data/amazon_2023/raw"
LICENSE = "unspecified-mcauley-lab-internal-use-only"  # RIH-2 risk R1: no explicit licence published
CATEGORY_RE = re.compile(r"^[A-Za-z0-9_]+$")

REVIEWS = TableSpec("amazon_reviews", "amazon_reviews_2023", LICENSE, (
    Key("parent_asin", "parent_asin"), Key("asin", "asin"), Key("user_id", "user_id"),
    Key("rating", "rating", "float"), Key("timestamp_ms", "timestamp", "int")))
META = TableSpec("amazon_meta", "amazon_reviews_2023", LICENSE, (Key("parent_asin", "parent_asin"),))


def run(category: str, landing_root: str, target: str, ingest_date: str, base_url: str = BASE_URL,
        kinds: tuple[str, ...] = ("reviews", "meta")) -> dict:
    if not CATEGORY_RE.match(category):
        raise ValueError("invalid category")
    sink = make_sink(target)
    out = {}
    for kind in kinds:
        folder, name, spec = (("review_categories", f"{category}.jsonl.gz", REVIEWS) if kind == "reviews"
                              else ("meta_categories", f"meta_{category}.jsonl.gz", META))
        status, res = ingest_remote_file(f"{base_url}/{folder}/{name}", spec, sink, landing_root, ingest_date,
                                         source_dir="amazon")
        out[name] = (status, res)
    return out


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--category", default=os.environ.get("AMAZON_CATEGORY", "All_Beauty"))
    ap.add_argument("--landing", default=os.environ.get("LANDING_ROOT", "./landing"))
    ap.add_argument("--target", default=os.environ.get("BRONZE_TARGET", "duckdb:./bip.duckdb"))
    ap.add_argument("--ingest-date", default=os.environ.get("INGEST_DATE", date.today().isoformat()))
    ap.add_argument("--base-url", default=os.environ.get("AMAZON_BASE_URL", BASE_URL))
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    for name, (status, res) in run(a.category, a.landing, a.target, a.ingest_date, a.base_url).items():
        print(name, status, res)


if __name__ == "__main__":
    main()
