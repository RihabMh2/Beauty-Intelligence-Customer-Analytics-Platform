-- grain: 1 row per parent_asin. Current-state dimension (Amazon is a static snapshot).
select
    {{ bip_sk(['i.parent_asin']) }} as product_sk,
    i.parent_asin, i.title, i.store, i.brand_raw, b.brand_sk, c.category_sk, i.main_category,
    i.price as list_price, i.average_rating, i.rating_number,
    i.upc_raw, i.item_form, i.skin_type, i.hair_type, i.scent, i.item_volume, i.manufacturer,
    exists (select 1 from {{ ref('silver_amazon_item_barcode') }} x where x.parent_asin = i.parent_asin) as has_barcode
from {{ ref('silver_amazon_item') }} i
left join {{ ref('dim_brand') }} b on b.brand_key = i.brand_key
left join {{ ref('dim_category') }} c on c.source = 'amazon' and c.category_name = i.main_category
