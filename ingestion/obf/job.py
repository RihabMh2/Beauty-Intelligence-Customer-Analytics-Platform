"""Cloud Run Job: Open Beauty Facts bulk exports -> GCS landing -> bronze.

  --mode delta : daily; files listed in delta/index.txt (last 14 days) not yet in the ledger
  --mode full  : weekly; openbeautyfacts-products.jsonl.gz. Records the set of codes present in the export in
                 bronze.obf_full_codes (done inside the sink load transaction) so silver can flag deletions (deltas never signal deletions).

Bulk exports only - the product API is never used for extraction. Generic User-Agent, no personal data.
Upsert semantics: insert only rows whose (code, last_modified_t) is new; silver keeps the latest per code.
"""
from __future__ import annotations

import argparse
import logging
import os
import urllib.request
from datetime import date, datetime, timezone

from ..common import fetch
from ..common.pipeline import ingest_remote_file
from ..common.sinks import DuckDBSink, Key, TableSpec, make_sink

BASE = "https://static.openbeautyfacts.org/data"
LICENSE = "ODbL-1.0 (database); DbCL-1.0 (contents); CC-BY-SA (images)"
SPEC = TableSpec("obf_products", "open_beauty_facts", LICENSE,
                 (Key("code", "code"), Key("last_modified_t", "last_modified_t", "int")),
                 dedup_keys=("code", "last_modified_t"), full_codes_table="obf_full_codes")


def delta_files(base: str, user_agent: str) -> list[str]:
    req = urllib.request.Request(f"{base}/delta/index.txt", headers={"User-Agent": user_agent})
    with urllib.request.urlopen(req, timeout=60) as r:
        names = [l.strip() for l in r.read().decode().splitlines() if l.strip()]
    return sorted(set(names))  # oldest first -> latest last_modified_t wins deterministically


def run(mode: str, landing_root: str, target: str, ingest_date: str, base: str = BASE,
        user_agent: str = fetch.DEFAULT_USER_AGENT) -> dict:
    sink = make_sink(target)
    out = {}
    if mode == "delta":
        for name in delta_files(base, user_agent):
            out[name] = ingest_remote_file(f"{base}/delta/{name}", SPEC, sink, landing_root, ingest_date, "delta", user_agent, "obf")
    elif mode == "full":
        name = "openbeautyfacts-products.jsonl.gz"
        status, res = ingest_remote_file(f"{base}/{name}", SPEC, sink, landing_root, ingest_date, "full", user_agent, "obf")
        out[name] = (status, res)
    else:
        raise ValueError("mode must be delta or full")
    return out


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["delta", "full"], default=os.environ.get("OBF_MODE", "delta"))
    ap.add_argument("--landing", default=os.environ.get("LANDING_ROOT", "./landing"))
    ap.add_argument("--target", default=os.environ.get("BRONZE_TARGET", "duckdb:./bip.duckdb"))
    ap.add_argument("--ingest-date", default=os.environ.get("INGEST_DATE", date.today().isoformat()))
    ap.add_argument("--base-url", default=os.environ.get("OBF_BASE_URL", BASE))
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    for name, (status, res) in run(a.mode, a.landing, a.target, a.ingest_date, a.base_url).items():
        print(name, status, res)


if __name__ == "__main__":
    main()
