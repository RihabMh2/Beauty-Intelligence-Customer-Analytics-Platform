"""Immutable landing zone: local directory (dev/test) or gs://<env>-bip-landing (GCS)."""
from __future__ import annotations

import os
import shutil


def landing_uri(root: str, source: str, ingest_date: str, name: str) -> str:
    return f"{root.rstrip('/')}/{source}/ingest_date={ingest_date}/{name}"


def put(local_path: str, uri: str) -> str:
    """Copy a local file to the landing URI. Returns the URI. Overwrite is idempotent (same bytes)."""
    if uri.startswith("gs://"):
        from google.cloud import storage  # lazy: not needed for local runs

        bucket, _, blob = uri[5:].partition("/")
        storage.Client().bucket(bucket).blob(blob).upload_from_filename(local_path)
    else:
        os.makedirs(os.path.dirname(uri), exist_ok=True)
        shutil.copyfile(local_path, uri)
    return uri
