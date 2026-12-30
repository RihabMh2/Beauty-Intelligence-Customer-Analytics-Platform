-- latest synthetic generation only (a re-generation with another seed/params replaces the previous batch downstream)
select {{ bip_star_except(['_data_origin', '_generation_id']) }}
from {{ source('bronze', 'syn_promotion_products') }}
where _ingest_ts = (select max(_ingest_ts) from {{ source('bronze', 'syn_promotion_products') }})
