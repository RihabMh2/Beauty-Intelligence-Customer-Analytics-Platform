-- grain: one row per loaded file version (source_system x source_file x source_last_modified), all domains.
-- Lineage: bronze_amazon / bronze_obf / bronze_synthetic ._ingest_ledger (BigQuery: one ledger per bronze dataset; DuckDB: the single
-- local bronze ledger, which already holds every source_system). Explicit, cast column list: the synthetic ledger lacks
-- source_last_modified, size_bytes, rows_quarantined, rows_skipped_existing, load_kind -> typed NULL / 0 / 'full' (whole-table loads).
{% set ts = dbt.type_timestamp() %}{% set str = dbt.type_string() %}{% set int = dbt.type_bigint() %}
{% if target.type == 'bigquery' %}
    {% set parts = [('bronze_amazon', false), ('bronze_obf', false), ('bronze_synthetic', true)] %}
{% else %}
    {% set parts = [('bronze_amazon', false)] %}
{% endif %}
{% for src, syn in parts %}
select
    cast(source_system as {{ str }}) as source_system,
    cast(source_file as {{ str }}) as source_file,
    {% if syn %}cast(null as {{ ts }}){% else %}cast(source_last_modified as {{ ts }}){% endif %} as source_last_modified,
    cast(sha256 as {{ str }}) as sha256,
    {% if syn %}cast(null as {{ int }}){% else %}cast(size_bytes as {{ int }}){% endif %} as size_bytes,
    cast(rows_loaded as {{ int }}) as rows_loaded,
    {% if syn %}cast(0 as {{ int }}){% else %}cast(rows_quarantined as {{ int }}){% endif %} as rows_quarantined,
    {% if syn %}cast(0 as {{ int }}){% else %}cast(rows_skipped_existing as {{ int }}){% endif %} as rows_skipped_existing,
    cast(ingest_date as date) as ingest_date,
    {% if syn %}cast('full' as {{ str }}){% else %}cast(load_kind as {{ str }}){% endif %} as load_kind,
    cast(table_name as {{ str }}) as table_name,
    cast(loaded_at as {{ ts }}) as loaded_at
from {{ source(src, '_ingest_ledger') }}
{% if not loop.last %}union all{% endif %}
{% endfor %}
