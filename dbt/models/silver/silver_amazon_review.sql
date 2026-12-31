-- grain: 1 row per review (review_id). Dedup on (user_id, asin, parent_asin, timestamp_ms), latest ingest wins.
with src as (
    select
        parent_asin, asin, user_id, rating, timestamp_ms, _ingest_ts, _source_file,
        {{ bip_json_str('_raw', '$.title') }} as review_title,
        {{ bip_json_str('_raw', '$.text') }} as review_text,
        {{ dbt.safe_cast(bip_json_str('_raw', '$.helpful_vote'), dbt.type_int()) }} as helpful_vote,
        {{ bip_json_str('_raw', '$.verified_purchase') }} = 'true' as verified_purchase
    from {{ source('bronze_amazon', 'amazon_reviews') }}
    where parent_asin is not null and user_id is not null and timestamp_ms is not null
)
select
    {{ bip_sk(['user_id', 'asin', 'parent_asin', 'timestamp_ms']) }} as review_id,
    parent_asin, asin, user_id,
    cast(rating as {{ dbt.type_float() }}) as rating,
    {{ bip_ts_from_ms('timestamp_ms') }} as review_ts,
    helpful_vote, verified_purchase, review_title, review_text,
    length(review_text) as text_length,
    _ingest_ts, _source_file
from src
where true
qualify row_number() over (
    partition by user_id, asin, parent_asin, timestamp_ms order by _ingest_ts desc, _source_file) = 1
