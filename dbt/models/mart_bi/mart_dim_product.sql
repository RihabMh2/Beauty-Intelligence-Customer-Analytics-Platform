-- grain: parent_asin (Amazon). No upc_raw / manufacturer / store text. Includes the '-1' Unknown member.
{{ config(alias='dim_product') }}
select
    p.product_sk, p.parent_asin, p.title, coalesce(p.brand_sk, '-1') as brand_sk, coalesce(p.category_sk, '-1') as category_sk,
    p.list_price, p.average_rating, p.rating_number, p.has_barcode,
    exists (select 1 from {{ ref('bridge_product_match') }} b where b.product_sk = p.product_sk) as has_obf_match,
    p.skin_type, p.hair_type, p.item_form, p.scent, p.item_volume,
    'amazon' as data_origin
from {{ ref('dim_product_amazon') }} p
union all
select '-1', 'unknown', 'Unknown product', '-1', '-1', null, null, null, false, false, null, null, null, null, null, 'unknown'
