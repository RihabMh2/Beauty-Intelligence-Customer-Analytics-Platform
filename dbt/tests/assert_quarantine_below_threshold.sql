-- >0.1% (var quarantine_max_ratio) invalid JSON lines in any loaded file fails the build (quarantine must stay exceptional).
select source_file, rows_quarantined, rows_loaded + rows_skipped_existing + rows_quarantined as total
from {{ source('bronze', '_ingest_ledger') }}
where rows_quarantined > {{ var('quarantine_max_ratio', 0.001) }} * (rows_loaded + rows_skipped_existing + rows_quarantined)
