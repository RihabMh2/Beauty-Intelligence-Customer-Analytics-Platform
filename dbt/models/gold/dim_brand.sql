-- grain: 1 row per conformed brand (brand_key = normalised, synonym-resolved name). Pivot between Amazon and OBF.
with amz as (
    select brand_key, count(*) as amazon_item_count, max(brand_raw) as amazon_brand_name
    from {{ ref('silver_amazon_item') }} where brand_key is not null group by 1
), obf as (
    select coalesce(s.canonical_norm, p.brand_norm) as brand_key, count(*) as obf_product_count, max(p.brands_raw) as obf_brand_name
    from {{ ref('silver_obf_product') }} p
    left join {{ ref('brand_synonyms') }} s on s.alias_norm = p.brand_norm
    where not p.is_deleted and p.brand_norm is not null group by 1
)
select
    {{ bip_sk(['coalesce(a.brand_key, o.brand_key)']) }} as brand_sk,
    coalesce(a.brand_key, o.brand_key) as brand_key,
    coalesce(a.amazon_brand_name, o.obf_brand_name) as brand_name,
    a.brand_key is not null as in_amazon,
    o.brand_key is not null as in_obf,
    coalesce(a.amazon_item_count, 0) as amazon_item_count,
    coalesce(o.obf_product_count, 0) as obf_product_count
from amz a full outer join obf o on a.brand_key = o.brand_key
