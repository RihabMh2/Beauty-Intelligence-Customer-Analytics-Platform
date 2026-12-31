-- grain: 1 row per OBF code (latest last_modified_t). Deleted products (absent from the latest full export and not
-- modified after it) are flagged is_deleted and excluded from gold (R6: deltas never signal deletions).
with latest_key as (  -- pick the winning row on small keys first, then fetch the (large) raw JSON
    select code, last_modified_t, _source_file
    from {{ source('bronze_obf', 'obf_products') }}
    where code is not null and code <> ''
    qualify row_number() over (partition by code order by last_modified_t desc, _ingest_ts desc, _source_file desc) = 1
), latest as (
    select b.code, b.last_modified_t, b._raw, b._ingest_ts, b._source_file
    from {{ source('bronze_obf', 'obf_products') }} b
    join latest_key k on k.code = b.code and k.last_modified_t = b.last_modified_t and k._source_file = b._source_file
), full_meta as (
    select max(_full_last_modified) as full_ts, count(*) as n_full from {{ source('bronze_obf', 'obf_full_codes') }}
)
select
    l.code,
    {{ bip_norm_barcode('l.code') }} as barcode_norm,
    {{ bip_json_str('l._raw', '$.product_name') }} as product_name,
    {{ bip_json_str('l._raw', '$.brands') }} as brands_raw,
    {{ bip_norm_brand(bip_split_first(bip_json_str('l._raw', '$.brands'), ',')) }} as brand_norm,
    {{ bip_json_array_str('l._raw', '$.categories_tags') }} as categories_tags_json,
    {{ bip_json_str('l._raw', '$.categories_tags[0]') }} as top_category_tag,
    {{ bip_json_str('l._raw', '$.quantity') }} as quantity,
    {{ bip_json_str('l._raw', '$.ingredients_text') }} as ingredients_text,
    {{ bip_json_array_str('l._raw', '$.labels_tags') }} as labels_tags_json,
    {{ bip_json_array_str('l._raw', '$.countries_tags') }} as countries_tags_json,
    {{ bip_ts_from_s(dbt.safe_cast(bip_json_str("l._raw", "$.created_t"), dbt.type_bigint())) }} as created_ts,
    {{ bip_ts_from_s('l.last_modified_t') }} as last_modified_ts,
    (f.n_full > 0
     and not exists (select 1 from {{ source('bronze_obf', 'obf_full_codes') }} c where c.code = l.code)
     and {{ bip_ts_from_s('l.last_modified_t') }} < f.full_ts) as is_deleted,
    -- change_ts: when this state became true (deletion is observed at the full export that omits the code)
    case when (f.n_full > 0 and not exists (select 1 from {{ source('bronze_obf', 'obf_full_codes') }} c2 where c2.code = l.code)
               and {{ bip_ts_from_s('l.last_modified_t') }} < f.full_ts) then f.full_ts
         else {{ bip_ts_from_s('l.last_modified_t') }} end as change_ts,
    l._ingest_ts, l._source_file
from latest l cross join full_meta f
