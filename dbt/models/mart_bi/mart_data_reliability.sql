-- grain: one row per ingested file version (source table x load). Built from silver_ingest_ledger (union of the bronze ledgers).
-- tests_run / tests_failed from the contract are NOT included: dbt test results are not queryable from a model
-- (follow-up: load run_results.json into a bronze table in the orchestrator).
{{ config(alias='data_reliability') }}
select
    source_system, table_name, source_file, loaded_at as run_ts, loaded_at,
    rows_loaded + rows_skipped_existing as row_count,
    lag(rows_loaded + rows_skipped_existing) over (partition by source_file order by loaded_at) as prev_row_count,
    rows_quarantined as quarantined_rows,
    case when source_system like 'amazon%' then 'amazon' when source_system like 'open_beauty%' then 'obf' else 'synthetic' end as data_origin
from {{ ref('silver_ingest_ledger') }}
