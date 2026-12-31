"""Load generator Parquet output into bronze (append-only, idempotent on table + file sha256).

  python -m synthetic_gen.load_bronze --dir out/ --target duckdb:/tmp/bip.duckdb
For BigQuery, the same Parquet files are loaded with a native Parquet load job (see docs/runbook); this module
only implements the local engine used for tests.
"""
from __future__ import annotations

import argparse
import json
import os
from datetime import datetime, timezone


def load(dir_: str, db: str, ingest_date: str | None = None) -> dict:
    import duckdb

    man = json.load(open(os.path.join(dir_, "_manifest.json")))
    con = duckdb.connect(db)
    con.execute("CREATE SCHEMA IF NOT EXISTS bronze")
    con.execute("""CREATE TABLE IF NOT EXISTS bronze._ingest_ledger(
        source_system VARCHAR, source_file VARCHAR, source_last_modified TIMESTAMP, sha256 VARCHAR, size_bytes BIGINT,
        rows_loaded BIGINT, rows_quarantined BIGINT, rows_skipped_existing BIGINT, ingest_date DATE, load_kind VARCHAR,
        table_name VARCHAR, loaded_at TIMESTAMP, PRIMARY KEY (source_system, source_file, source_last_modified))""")
    now = datetime.now(timezone.utc).replace(tzinfo=None)
    ing = ingest_date or now.date().isoformat()
    out = {}
    for name, info in man["tables"].items():
        fn = f"{name}.parquet"
        # ledger "last modified" analogue for generated files = generation identity (sha256), kept in source_file
        key = f"{fn}@{info['sha256'][:16]}"
        done = con.execute("SELECT count(*) FROM bronze._ingest_ledger WHERE source_system='synthetic_generator' AND source_file=?", [key]).fetchone()[0]
        if done:
            out[name] = "skipped"
            continue
        path = os.path.join(dir_, fn).replace("'", "''")
        con.execute("BEGIN")
        con.execute(f"""CREATE TABLE IF NOT EXISTS bronze.syn_{name} AS
            SELECT *, NULL::TIMESTAMP AS _ingest_ts, NULL::VARCHAR AS _source_file, NULL::VARCHAR AS _generation_id,
                   'synthetic' AS _data_origin FROM read_parquet('{path}') WHERE FALSE""")
        con.execute(f"""INSERT INTO bronze.syn_{name}
            SELECT *, ?::TIMESTAMP, ?, ?, 'synthetic' FROM read_parquet('{path}')""", [now, key, info["sha256"]])
        con.execute("INSERT INTO bronze._ingest_ledger VALUES ('synthetic_generator', ?, ?, ?, ?, ?, 0, 0, ?, 'full', ?, ?)",
                    [key, now, info["sha256"], os.path.getsize(os.path.join(dir_, fn)), info["rows"], ing, f"syn_{name}", now])
        con.execute("COMMIT")
        out[name] = info["rows"]
    con.close()
    return out


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", required=True)
    ap.add_argument("--target", required=True)
    a = ap.parse_args(argv)
    kind, _, rest = a.target.partition(":")
    if kind != "duckdb":
        raise SystemExit("only duckdb implemented locally; use a BigQuery Parquet load job in the pipeline")
    print(load(a.dir, rest))


if __name__ == "__main__":
    main()
