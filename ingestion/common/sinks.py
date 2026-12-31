"""Bronze sinks.

Bronze table shape (append-only, one table per source entity):
  <key columns>, _raw JSON, _ingest_ts, _ingest_date, _source_file, _source_last_modified,
  _source_system, _license, _load_kind
Invalid JSON lines go to bronze._quarantine (never silently dropped).
Idempotency:
  * ledger key = (source_system, source_file, source_last_modified): an already-loaded file version is skipped;
  * if a previous attempt crashed after inserting but before the ledger write, the load first deletes rows of
    that exact (file, last_modified) -> safe to re-run;
  * optional `dedup_keys`: rows whose key already exists in the table are not inserted (OBF upsert semantics
    on code + last_modified_t).

DuckDB is the local/test engine (tested). BigQuerySink is the production implementation; it is NOT exercised
in this repo's tests (no GCP project/credentials are used before approval on RIH-2).
"""
from __future__ import annotations

import os
from dataclasses import dataclass, field
from datetime import datetime, timezone


@dataclass(frozen=True)
class Key:
    name: str
    json_key: str
    kind: str = "string"  # string | float | int


@dataclass(frozen=True)
class TableSpec:
    table: str
    source_system: str
    license: str
    keys: tuple[Key, ...]
    dedup_keys: tuple[str, ...] = ()
    # For full exports: replace this table with ALL codes present in the file (incl. rows skipped by dedup),
    # so downstream can flag deletions. Column used = first dedup key.
    full_codes_table: str | None = None


@dataclass
class LoadResult:
    rows_loaded: int = 0
    rows_quarantined: int = 0
    rows_skipped_existing: int = 0


@dataclass(frozen=True)
class FileInfo:
    name: str
    last_modified: datetime
    size_bytes: int
    sha256: str
    landing_uri: str
    ingest_date: str  # YYYY-MM-DD
    load_kind: str = "full"  # full | delta
    local_path: str | None = None


class DuckDBSink:
    def __init__(self, path: str, now=lambda: datetime.now(timezone.utc)):
        import duckdb

        self.con = duckdb.connect(path)
        self.con.execute("SET memory_limit='2GB'")  # large files spill to the DB's .tmp dir instead of OOM
        self.now = now
        self.ensure()

    def ensure(self):
        c = self.con
        c.execute("CREATE SCHEMA IF NOT EXISTS bronze")
        c.execute(
            """CREATE TABLE IF NOT EXISTS bronze._ingest_ledger(
                 source_system VARCHAR, source_file VARCHAR, source_last_modified TIMESTAMP,
                 sha256 VARCHAR, size_bytes BIGINT, rows_loaded BIGINT, rows_quarantined BIGINT,
                 rows_skipped_existing BIGINT, ingest_date DATE, load_kind VARCHAR, table_name VARCHAR,
                 loaded_at TIMESTAMP, PRIMARY KEY (source_system, source_file, source_last_modified))"""
        )
        c.execute(
            """CREATE TABLE IF NOT EXISTS bronze.obf_full_codes(
                 code VARCHAR, _full_file VARCHAR, _full_last_modified TIMESTAMP)"""
        )
        c.execute(
            """CREATE TABLE IF NOT EXISTS bronze._quarantine(
                 source_system VARCHAR, source_file VARCHAR, line_no BIGINT, raw_line VARCHAR,
                 _ingest_ts TIMESTAMP)"""
        )

    @staticmethod
    def _cast(kind: str) -> str:
        return {"string": "VARCHAR", "float": "DOUBLE", "int": "BIGINT"}[kind]

    def ledger_has(self, source_system: str, name: str, last_modified: datetime) -> bool:
        lm = last_modified.astimezone(timezone.utc).replace(tzinfo=None)
        return (
            self.con.execute(
                "SELECT count(*) FROM bronze._ingest_ledger WHERE source_system=? AND source_file=? AND source_last_modified=?",
                [source_system, name, lm],
            ).fetchone()[0]
            > 0
        )

    def load(self, spec: TableSpec, f: FileInfo) -> LoadResult:
        c = self.con
        lm = f.last_modified.astimezone(timezone.utc).replace(tzinfo=None)
        ts = self.now().astimezone(timezone.utc).replace(tzinfo=None)
        key_cols = ", ".join(
            f"TRY_CAST(json_extract_string(_raw, '$.{k.json_key}') AS {self._cast(k.kind)}) AS {k.name}" for k in spec.keys
        )
        key_defs = ", ".join(f"{k.name} {self._cast(k.kind)}" for k in spec.keys)
        c.execute(
            f"""CREATE TABLE IF NOT EXISTS bronze.{spec.table}({key_defs}, _raw JSON, _ingest_ts TIMESTAMP,
                 _ingest_date DATE, _source_file VARCHAR, _source_last_modified TIMESTAMP,
                 _source_system VARCHAR, _license VARCHAR, _load_kind VARCHAR)"""
        )
        c.execute("BEGIN")
        try:
            # crash-recovery: remove a partial earlier attempt of this exact file version
            c.execute(f"DELETE FROM bronze.{spec.table} WHERE _source_file=? AND _source_last_modified=?", [f.name, lm])
            c.execute("DELETE FROM bronze._quarantine WHERE source_system=? AND source_file=?", [spec.source_system, f.name])
            # _stg is a VIEW over the file (no copy of the raw text); only small key tables are materialised
            c.execute("DROP VIEW IF EXISTS _stg")
            c.execute(
                f"""CREATE TEMP VIEW _stg AS
                   SELECT row_number() OVER () AS line_no, line AS raw_line
                   FROM read_csv('{f.local_path.replace("'", "''")}', columns={{'line':'VARCHAR'}}, delim='\\x01', quote='',
                                 escape='', header=false, auto_detect=false, max_line_size=67108864)"""
            )
            c.execute(
                """INSERT INTO bronze._quarantine SELECT ?, ?, line_no, raw_line, ? FROM _stg
                   WHERE raw_line IS NULL OR NOT json_valid(raw_line)""",
                [spec.source_system, f.name, ts],
            )
            quarantined = c.execute("SELECT count(*) FROM bronze._quarantine WHERE source_file=? AND source_system=?", [f.name, spec.source_system]).fetchone()[0]
            c.execute(
                f"""CREATE OR REPLACE TEMP TABLE _parsed AS
                    SELECT line_no, {key_cols} FROM (SELECT line_no, raw_line AS _raw FROM _stg WHERE json_valid(raw_line))"""
            )
            total_valid = c.execute("SELECT count(*) FROM _parsed").fetchone()[0]
            if spec.dedup_keys:
                dk = ", ".join(spec.dedup_keys)
                on = " AND ".join(f"t.{k} IS NOT DISTINCT FROM p.{k}" for k in spec.dedup_keys)
                c.execute(
                    f"""CREATE OR REPLACE TEMP TABLE _ins AS
                        SELECT * EXCLUDE rn FROM (SELECT *, row_number() OVER (PARTITION BY {dk} ORDER BY line_no) rn FROM _parsed) p
                        WHERE rn = 1 AND NOT EXISTS (SELECT 1 FROM bronze.{spec.table} t WHERE {on})"""
                )
            else:
                c.execute("CREATE OR REPLACE TEMP TABLE _ins AS SELECT * FROM _parsed")
            n_ins = c.execute("SELECT count(*) FROM _ins").fetchone()[0]
            if spec.full_codes_table and f.load_kind == "full":
                c.execute(f"DELETE FROM bronze.{spec.full_codes_table}")
                c.execute(f"INSERT INTO bronze.{spec.full_codes_table} SELECT DISTINCT {spec.dedup_keys[0]}, ?, ?::TIMESTAMP FROM _parsed WHERE {spec.dedup_keys[0]} IS NOT NULL",
                          [f.name, lm])
            c.execute(
                f"""INSERT INTO bronze.{spec.table}
                    SELECT {", ".join("i."+k.name for k in spec.keys)}, s.raw_line::JSON, ?::TIMESTAMP, ?::DATE, ?,
                           ?::TIMESTAMP, ?, ?, ?
                    FROM _ins i JOIN _stg s USING (line_no)""",
                [ts, f.ingest_date, f.name, lm, spec.source_system, spec.license, f.load_kind],
            )
            c.execute(
                "INSERT OR REPLACE INTO bronze._ingest_ledger VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                [spec.source_system, f.name, lm, f.sha256, f.size_bytes, n_ins, quarantined,
                 total_valid - n_ins, f.ingest_date, f.load_kind, spec.table, ts],
            )
            c.execute("COMMIT")
        except Exception:
            c.execute("ROLLBACK")
            raise
        return LoadResult(n_ins, quarantined, total_valid - n_ins)

    def close(self):
        self.con.close()


class BigQuerySink:
    """Production sink (NOT run in tests). Load job: GCS gz file -> CSV single STRING column (delimiter \\x01,
    no quoting) into a temp staging table, then one multi-statement transaction does quarantine split,
    delete-of-partial-attempt, dedup insert and ledger write. Requires bronze tables/ledger pre-created by
    Terraform (T2) or `ensure()`; dataset is regional (europe-west1)."""

    def __init__(self, project: str, dataset: str = "bronze", location: str = os.environ.get("BQ_LOCATION", "EU"), now=lambda: datetime.now(timezone.utc)):
        from google.cloud import bigquery

        self.bq = bigquery
        self.client = bigquery.Client(project=project, location=location)
        self.project, self.dataset, self.now = project, dataset, now

    def _t(self, name: str) -> str:
        return f"`{self.project}.{self.dataset}.{name}`"

    def ensure(self):
        from google.api_core.exceptions import NotFound
        try:  # on GCP Terraform owns the dataset; the job service account has no datasets.create
            self.client.get_dataset(f"{self.project}.{self.dataset}")
        except NotFound:
            self.client.query(f"CREATE SCHEMA IF NOT EXISTS `{self.project}.{self.dataset}`").result()
        self.client.query(
            f"""CREATE TABLE IF NOT EXISTS {self._t('_ingest_ledger')}(
                 source_system STRING, source_file STRING, source_last_modified TIMESTAMP, sha256 STRING,
                 size_bytes INT64, rows_loaded INT64, rows_quarantined INT64, rows_skipped_existing INT64,
                 ingest_date DATE, load_kind STRING, table_name STRING, loaded_at TIMESTAMP)"""
        ).result()
        self.client.query(
            f"""CREATE TABLE IF NOT EXISTS {self._t('_quarantine')}(source_system STRING, source_file STRING,
                 line_no INT64, raw_line STRING, _ingest_ts TIMESTAMP)"""
        ).result()

    def ledger_has(self, source_system: str, name: str, last_modified: datetime) -> bool:
        q = self.client.query(
            f"SELECT COUNT(*) c FROM {self._t('_ingest_ledger')} WHERE source_system=@s AND source_file=@f AND source_last_modified=@m",
            job_config=self.bq.QueryJobConfig(query_parameters=[
                self.bq.ScalarQueryParameter("s", "STRING", source_system),
                self.bq.ScalarQueryParameter("f", "STRING", name),
                self.bq.ScalarQueryParameter("m", "TIMESTAMP", last_modified)]))
        return list(q.result())[0].c > 0

    def load(self, spec: TableSpec, f: FileInfo) -> LoadResult:
        bq = self.bq
        stg = f"{self.project}.{self.dataset}._stg_{spec.table}"
        job = self.client.load_table_from_uri(
            f.landing_uri, stg,
            job_config=bq.LoadJobConfig(
                source_format=bq.SourceFormat.CSV, field_delimiter="\x01", quote_character="",
                schema=[bq.SchemaField("raw_line", "STRING")], write_disposition="WRITE_TRUNCATE",
                max_bad_records=0))
        job.result()
        cast = {"string": "STRING", "float": "FLOAT64", "int": "INT64"}
        key_defs = ", ".join(f"{k.name} {cast[k.kind]}" for k in spec.keys)
        self.client.query(
            f"""CREATE TABLE IF NOT EXISTS {self._t(spec.table)}({key_defs}, _raw JSON, _ingest_ts TIMESTAMP,
                 _ingest_date DATE, _source_file STRING, _source_last_modified TIMESTAMP,
                 _source_system STRING, _license STRING, _load_kind STRING)""").result()
        if spec.full_codes_table:
            self.client.query(
                f"""CREATE TABLE IF NOT EXISTS {self._t(spec.full_codes_table)}(
                     code STRING, _full_file STRING, _full_last_modified TIMESTAMP)""").result()
        key_cols = ", ".join(f"SAFE_CAST(JSON_VALUE(_raw, '$.{k.json_key}') AS {cast[k.kind]}) AS {k.name}" for k in spec.keys)
        names = ", ".join(k.name for k in spec.keys)
        dedup = ""
        if spec.dedup_keys:
            # BigQuery needs plain equalities in a correlated EXISTS; NULL-safe via IFNULL on a sentinel
            on = " AND ".join(f"IFNULL(CAST(t.{k} AS STRING), '~NULL~') = IFNULL(CAST(p.{k} AS STRING), '~NULL~')"
                              for k in spec.dedup_keys)
            part = ", ".join(spec.dedup_keys)
            dedup = f"""WHERE NOT EXISTS (SELECT 1 FROM {self._t(spec.table)} t WHERE {on})
                        QUALIFY ROW_NUMBER() OVER (PARTITION BY {part} ORDER BY 1) = 1"""
        full_codes_sql = ""
        if spec.full_codes_table and f.load_kind == "full":
            kc = spec.dedup_keys[0]
            full_codes_sql = f"""DELETE FROM {self._t(spec.full_codes_table)} WHERE TRUE;
        INSERT INTO {self._t(spec.full_codes_table)} SELECT DISTINCT JSON_VALUE(_raw, '$.{kc}'), '{f.name}', lm
          FROM (SELECT SAFE.PARSE_JSON(raw_line) AS _raw FROM `{stg}`) WHERE _raw IS NOT NULL AND JSON_VALUE(_raw, '$.{kc}') IS NOT NULL;"""
        script = f"""
        DECLARE lm TIMESTAMP DEFAULT TIMESTAMP('{f.last_modified.astimezone(timezone.utc).isoformat()}');
        BEGIN TRANSACTION;
        DELETE FROM {self._t(spec.table)} WHERE _source_file='{f.name}' AND _source_last_modified=lm;
        DELETE FROM {self._t('_quarantine')} WHERE source_system='{spec.source_system}' AND source_file='{f.name}';
        INSERT INTO {self._t('_quarantine')}
          SELECT '{spec.source_system}', '{f.name}', ROW_NUMBER() OVER (), raw_line, CURRENT_TIMESTAMP()
          FROM `{stg}` WHERE SAFE.PARSE_JSON(raw_line) IS NULL;
        INSERT INTO {self._t(spec.table)} ({names}, _raw, _ingest_ts, _ingest_date, _source_file,
              _source_last_modified, _source_system, _license, _load_kind)
          SELECT p.*, CURRENT_TIMESTAMP(), DATE '{f.ingest_date}', '{f.name}', lm, '{spec.source_system}',
                 '{spec.license}', '{f.load_kind}'
          FROM (SELECT {key_cols}, _raw FROM (SELECT SAFE.PARSE_JSON(raw_line) AS _raw FROM `{stg}`)
                WHERE _raw IS NOT NULL) p {dedup};
        {full_codes_sql}
        COMMIT TRANSACTION;"""
        self.client.query(script).result()
        # counts for the ledger come from the quarantine table and the inserted rows of this file version
        r = list(self.client.query(
            f"""SELECT (SELECT COUNT(*) FROM {self._t(spec.table)} WHERE _source_file='{f.name}' AND _source_last_modified=lm) n,
                       (SELECT COUNT(*) FROM {self._t('_quarantine')} WHERE source_file='{f.name}') q
                FROM (SELECT TIMESTAMP('{f.last_modified.astimezone(timezone.utc).isoformat()}') lm)""").result())[0]
        self.client.query(
            f"""INSERT INTO {self._t('_ingest_ledger')} VALUES ('{spec.source_system}','{f.name}',
                TIMESTAMP('{f.last_modified.astimezone(timezone.utc).isoformat()}'),'{f.sha256}',{f.size_bytes},
                {r.n},{r.q},0,DATE '{f.ingest_date}','{f.load_kind}','{spec.table}',CURRENT_TIMESTAMP())""").result()
        return LoadResult(r.n, r.q, 0)


def make_sink(target: str):
    """target: 'duckdb:<path>' or 'bigquery:<project>.<dataset>'."""
    kind, _, rest = target.partition(":")
    if kind == "duckdb":
        return DuckDBSink(rest)
    if kind == "bigquery":
        project, _, dataset = rest.partition(".")
        s = BigQuerySink(project, dataset or "bronze")
        s.ensure()
        return s
    raise ValueError(f"unknown target {target!r}")
