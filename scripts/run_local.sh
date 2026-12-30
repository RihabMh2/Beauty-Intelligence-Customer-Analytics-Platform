#!/usr/bin/env bash
# Local end-to-end on All_Beauty + OBF (DuckDB). No cloud access beyond public HTTPS downloads.
#   VENV=/path/to/venv scripts/run_local.sh [work_dir]
# Requires: pip install -r requirements.txt. Uses a generated throw-away salt unless BIP_REVIEWER_SALT is set.
set -euo pipefail
cd "$(dirname "$0")/.."
PY=${VENV:+$VENV/bin/}python; DBT=${VENV:+$VENV/bin/}dbt
W=${1:-/tmp/bip-local}; mkdir -p "$W"; DB="$W/bip.duckdb"
export BIP_DUCKDB_PATH="$DB" DBT_PROFILES_DIR="$PWD/dbt"
export BIP_REVIEWER_SALT=${BIP_REVIEWER_SALT:-$($PY -c 'import secrets;print(secrets.token_hex(16))')}
D=$(date +%F)
$PY -m ingestion.amazon.job --category All_Beauty --landing "$W/landing" --target "duckdb:$DB" --ingest-date "$D"
$PY -m ingestion.obf.job --mode full  --landing "$W/landing" --target "duckdb:$DB" --ingest-date "$D"
$PY -m ingestion.obf.job --mode delta --landing "$W/landing" --target "duckdb:$DB" --ingest-date "$D"
$PY -m ingestion.common.salt --target "duckdb:$DB"
( cd dbt && $DBT seed && $DBT run --select silver_amazon_item )
$PY - <<PYEOF
import duckdb; c=duckdb.connect("$DB")
c.execute("copy (select parent_asin, rating_number, price from silver.silver_amazon_item) to '$W/products.parquet' (format parquet)")
PYEOF
$PY -m synthetic_gen.generate --products "$W/products.parquet" --out "$W/gen" --customers ${CUSTOMERS:-5000} --orders ${ORDERS:-50000} --stores ${STORES:-10} --assortment-per-store 300
$PY -m synthetic_gen.load_bronze --dir "$W/gen" --target "duckdb:$DB"
( cd dbt && $DBT source freshness || true; $DBT build )
$PY scripts/validate_barcode_match.py "$DB"
