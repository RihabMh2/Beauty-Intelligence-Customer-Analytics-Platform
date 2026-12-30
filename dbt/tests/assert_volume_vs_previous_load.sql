-- §7 volumetry vs previous load (+-30%) on full-file loads of the same source file. Passes when no previous load.
with loads as (
    select source_file, rows_loaded + rows_skipped_existing as rows_in_file, loaded_at,
           lag(rows_loaded + rows_skipped_existing) over (partition by source_file order by loaded_at) as prev_rows
    from {{ source('bronze', '_ingest_ledger') }} where load_kind = 'full'
)
select * from loads where prev_rows is not null and abs(rows_in_file - prev_rows) > {{ var('volume_tolerance', 0.3) }} * prev_rows
