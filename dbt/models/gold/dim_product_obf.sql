-- grain: 1 row per OBF code x version (SCD2 from snap_obf_product, timestamp strategy on change_ts).
-- A deleted product keeps its history but its last live version is closed (valid_to = deletion time, is_current=false).
select
    {{ bip_sk(['s.code', 's.dbt_valid_from']) }} as product_obf_version_sk,
    {{ bip_sk(['s.code']) }} as product_obf_sk,
    s.code, s.barcode_norm, s.product_name, s.brands_raw, b.brand_sk, c.category_sk, s.top_category_tag,
    s.quantity, s.ingredients_text, s.labels_tags_json, s.countries_tags_json,
    s.dbt_valid_from as valid_from, s.dbt_valid_to as valid_to, s.dbt_valid_to is null as is_current
from {{ ref('snap_obf_product') }} s
left join {{ ref('brand_synonyms') }} y on y.alias_norm = s.brand_norm
left join {{ ref('dim_brand') }} b on b.brand_key = coalesce(y.canonical_norm, s.brand_norm)
left join {{ ref('dim_category') }} c on c.source = 'obf' and c.category_name = s.top_category_tag
where not s.is_deleted
