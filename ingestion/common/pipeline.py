from __future__ import annotations

import logging
import os
import tempfile

from . import fetch, landing
from .sinks import FileInfo, LoadResult, TableSpec

log = logging.getLogger("ingest")


def ingest_remote_file(url: str, spec: TableSpec, sink, landing_root: str, ingest_date: str,
                       load_kind: str = "full", user_agent: str = fetch.DEFAULT_USER_AGENT,
                       source_dir: str = "") -> tuple[str, LoadResult | None]:
    """HEAD -> ledger check -> stream to landing (size+sha256) -> bronze load. Returns (status, result)."""
    meta = fetch.head(url, user_agent)
    if sink.ledger_has(spec.source_system, meta.name, meta.last_modified):
        log.info("skip %s (already loaded, Last-Modified=%s)", meta.name, meta.last_modified.isoformat())
        return "skipped", None
    with tempfile.TemporaryDirectory(prefix="bip-dl-") as tmp:
        local = os.path.join(tmp, meta.name)
        dl = fetch.download(meta, local, user_agent)
        uri = landing.landing_uri(landing_root, source_dir or spec.source_system, ingest_date, meta.name)
        landing.put(local, uri)
        info = FileInfo(meta.name, meta.last_modified, dl.size_bytes, dl.sha256, uri, ingest_date, load_kind, local)
        res = sink.load(spec, info)
    log.info("loaded %s rows=%d quarantined=%d skipped_existing=%d", meta.name, res.rows_loaded, res.rows_quarantined, res.rows_skipped_existing)
    return "loaded", res
