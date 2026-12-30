-- grain: store (current version). Includes the '-1' Unknown member. Facts carry the stable store_sk.
{{ config(alias='dim_store') }}
select store_sk, store_id, store_name, country_code, city, store_type, opened_date, 'synthetic' as data_origin
from {{ ref('dim_store') }} where is_current
union all
select '-1', 'unknown', 'Unknown', 'XX', null, null, null, 'unknown'
