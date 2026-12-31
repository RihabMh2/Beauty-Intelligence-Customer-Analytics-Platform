-- latest synthetic generation only (a re-generation with another seed/params replaces the previous batch downstream)
select {{ bip_star_except(['_data_origin', '_generation_id']) }}
from {{ source('bronze_synthetic', 'syn_product_price_history') }}
where _ingest_ts = (select max(_ingest_ts) from {{ source('bronze_synthetic', 'syn_product_price_history') }})
