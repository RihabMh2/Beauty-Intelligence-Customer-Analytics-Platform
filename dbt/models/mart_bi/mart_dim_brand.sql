-- grain: brand (brand_key). Pivot between Amazon and OBF. Includes the '-1' Unknown member.
{{ config(alias='dim_brand') }}
select brand_sk, brand_key, brand_name, in_amazon, in_obf, amazon_item_count, obf_product_count,
       case when in_amazon and in_obf then 'amazon+obf' when in_amazon then 'amazon' else 'obf' end as data_origin
from {{ ref('dim_brand') }}
union all
select '-1', 'unknown', 'Unknown', false, false, 0, 0, 'unknown'
