"""Replay ONE already-landed file into bronze, without re-downloading (DRE tool, T3).

Local (DuckDB) only for now; the BigQuery path reuses the same sink.load() but is NOT tested (no cloud approval).
  python tools/reliability/replay_from_landing.py --target duckdb:/path/bip.duckdb \
      --landing /path/landing --source open_beauty_facts --file <name> [--ingest-date YYYY-MM-DD] [--dry-run]
Steps: read the ledger row of the file -> locate landing/<dir>/ingest_date=<d>/<file> -> verify sha256 ->
delete ledger row + bronze rows of that exact file version -> sink.load() again (one transaction).
Exit code 2 if the sha256 of the landed file differs from the ledger (landing is supposed to be immutable).
"""
from __future__ import annotations

import argparse
import hashlib
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from ingestion.amazon.job import META, REVIEWS  # noqa: E402
from ingestion.common.sinks import FileInfo, make_sink  # noqa: E402
from ingestion.obf.job import SPEC as OBF  # noqa: E402

SPECS = {s.table: s for s in (REVIEWS, META, OBF)}
SRC_DIR = {"amazon_reviews_2023": "amazon", "open_beauty_facts": "obf"}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", required=True)
    ap.add_argument("--landing", required=True)
    ap.add_argument("--source", required=True)
    ap.add_argument("--file", required=True)
    ap.add_argument("--ingest-date")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    sink = make_sink(a.target)
    c = sink.con
    row = c.execute("""SELECT source_last_modified, sha256, size_bytes, ingest_date, load_kind, table_name
                       FROM bronze._ingest_ledger WHERE source_system=? AND source_file=?""", [a.source, a.file]).fetchone()
    if not row:
        print("no ledger row: nothing to replay (use the normal job)"); return 1
    lm, sha, size, idate, kind, table = row
    d = a.ingest_date or str(idate)
    path = f"{a.landing.rstrip('/')}/{SRC_DIR[a.source]}/ingest_date={d}/{a.file}"
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    if h.hexdigest() != sha:
        print(f"SHA MISMATCH landing={h.hexdigest()} ledger={sha}"); return 2
    n_before = c.execute(f"SELECT count(*) FROM bronze.{table} WHERE _source_file=? AND _source_last_modified=?", [a.file, lm]).fetchone()[0]
    print(f"file={a.file} table={table} bronze_rows_before={n_before} sha256=OK")
    if a.dry_run:
        return 0
    c.execute(f"DELETE FROM bronze.{table} WHERE _source_file=? AND _source_last_modified=?", [a.file, lm])
    c.execute("DELETE FROM bronze._ingest_ledger WHERE source_system=? AND source_file=? AND source_last_modified=?", [a.source, a.file, lm])
    res = sink.load(SPECS[table], FileInfo(a.file, lm.replace(tzinfo=__import__("datetime").timezone.utc), size, sha, path, str(idate), kind, path))
    print(f"replayed rows_loaded={res.rows_loaded} quarantined={res.rows_quarantined} skipped_existing={res.rows_skipped_existing}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
