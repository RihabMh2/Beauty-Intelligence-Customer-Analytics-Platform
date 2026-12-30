"""HTTP helpers: HEAD metadata and streaming download with size + sha256 verification.

No personal data is ever sent: the User-Agent is a generic, identifying product string.
"""
from __future__ import annotations

import hashlib
import os
import urllib.request
from dataclasses import dataclass
from email.utils import parsedate_to_datetime
from datetime import datetime, timezone

DEFAULT_USER_AGENT = "bip-ingest/1.0 (open-data batch ingestion; contact via project repository)"
CHUNK = 1024 * 1024


@dataclass(frozen=True)
class RemoteMeta:
    url: str
    name: str
    last_modified: datetime  # UTC
    content_length: int | None


@dataclass(frozen=True)
class Downloaded:
    path: str
    size_bytes: int
    sha256: str


def _request(url: str, user_agent: str, method: str = "GET") -> urllib.request.Request:
    return urllib.request.Request(url, method=method, headers={"User-Agent": user_agent})


def head(url: str, user_agent: str = DEFAULT_USER_AGENT, timeout: int = 60) -> RemoteMeta:
    with urllib.request.urlopen(_request(url, user_agent, "HEAD"), timeout=timeout) as r:
        lm = r.headers.get("Last-Modified")
        if not lm:
            raise RuntimeError(f"no Last-Modified header for {url}; cannot build idempotency key")
        cl = r.headers.get("Content-Length")
        return RemoteMeta(
            url=url,
            name=url.rsplit("/", 1)[-1],
            last_modified=parsedate_to_datetime(lm).astimezone(timezone.utc),
            content_length=int(cl) if cl else None,
        )


def download(meta: RemoteMeta, dest_path: str, user_agent: str = DEFAULT_USER_AGENT, timeout: int = 120) -> Downloaded:
    """Stream to `dest_path` (never decompressed) while hashing; verify Content-Length."""
    h = hashlib.sha256()
    size = 0
    os.makedirs(os.path.dirname(dest_path) or ".", exist_ok=True)
    tmp = dest_path + ".part"
    with urllib.request.urlopen(_request(meta.url, user_agent), timeout=timeout) as r, open(tmp, "wb") as out:
        while chunk := r.read(CHUNK):
            out.write(chunk)
            h.update(chunk)
            size += len(chunk)
    if meta.content_length is not None and size != meta.content_length:
        os.remove(tmp)
        raise RuntimeError(f"size check failed for {meta.name}: got {size}, expected {meta.content_length}")
    os.replace(tmp, dest_path)
    return Downloaded(dest_path, size, h.hexdigest())
