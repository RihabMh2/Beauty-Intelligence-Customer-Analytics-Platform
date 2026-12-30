-- grain: brand (brand_key). Pivot between Amazon and OBF. The injected Unknown member uses brand_key '-1' (reserved: normalised keys are alphanumeric, so it cannot collide with a real brand literally named "Unknown", key 'unknown'; fixes RIH-12 D-1).
{{ config(alias='dim_brand') }}
select brand_sk, brand_key, brand_name, in_amazon, in_obf, amazon_item_count, obf_product_count,
       case when in_amazon and in_obf then 'amazon+obf' when in_amazon then 'amazon' else 'obf' end as data_origin
from {{ ref('dim_brand') }}
union all
select '-1', '-1', 'Unknown', false, false, 0, 0, 'unknown'
