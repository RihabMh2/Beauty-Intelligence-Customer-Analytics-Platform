-- grain: 1 row per parent_asin (Amazon item). details.* extracted from the raw JSON map.
with src as (
    select
        parent_asin, _ingest_ts, _source_file,
        {{ bip_json_str('_raw', '$.title') }} as title,
        {{ bip_json_str('_raw', '$.main_category') }} as main_category,
        {{ bip_json_str('_raw', '$.store') }} as store,
        {{ dbt.safe_cast(bip_json_str('_raw', '$.price'), dbt.type_float()) }} as price,
        {{ dbt.safe_cast(bip_json_str('_raw', '$.average_rating'), dbt.type_float()) }} as average_rating,
        {{ dbt.safe_cast(bip_json_str('_raw', '$.rating_number'), dbt.type_int()) }} as rating_number,
        {{ bip_json_str('_raw', '$.details."Brand"') }} as details_brand,
        {{ bip_json_str('_raw', '$.details."UPC"') }} as upc_raw,
        {{ bip_json_str('_raw', '$.details."Item Form"') }} as item_form,
        {{ bip_json_str('_raw', '$.details."Skin Type"') }} as skin_type,
        {{ bip_json_str('_raw', '$.details."Hair Type"') }} as hair_type,
        {{ bip_json_str('_raw', '$.details."Scent"') }} as scent,
        {{ bip_json_str('_raw', '$.details."Item Volume"') }} as item_volume,
        {{ bip_json_str('_raw', '$.details."Manufacturer"') }} as manufacturer
    from {{ source('bronze_amazon', 'amazon_meta') }}
    where parent_asin is not null
), latest as (
    select * from src where true
    qualify row_number() over (partition by parent_asin order by _ingest_ts desc, _source_file) = 1
), normed as (
    select *,
        coalesce(nullif(trim(details_brand), ''), nullif(trim(store), '')) as brand_raw,
        {{ bip_norm_brand("coalesce(nullif(trim(details_brand), ''), nullif(trim(store), ''))") }} as brand_norm
    from latest
)
select
    n.parent_asin, n.title, n.main_category, n.store, n.brand_raw, n.brand_norm,
    coalesce(s.canonical_norm, n.brand_norm) as brand_key,
    n.price, n.average_rating, n.rating_number, n.upc_raw,
    n.item_form, n.skin_type, n.hair_type, n.scent, n.item_volume, n.manufacturer,
    n._ingest_ts, n._source_file
from normed n
left join {{ ref('brand_synonyms') }} s on s.alias_norm = n.brand_norm
