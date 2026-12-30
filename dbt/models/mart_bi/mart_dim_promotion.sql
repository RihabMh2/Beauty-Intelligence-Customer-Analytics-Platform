-- grain: promotion (current version).
{{ config(alias='dim_promotion') }}
select promotion_sk, promotion_id, promotion_name as name, promotion_type as type, discount_pct, start_date, end_date,
       'synthetic' as data_origin
from {{ ref('dim_promotion') }} where is_current
