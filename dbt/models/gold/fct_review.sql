-- grain: 1 row per review (review_id). user_id never leaves silver: reviewer_sk = sha256(salt || '|' || user_id);
-- salt (versioned) comes from private.reviewer_salt, not from code.
select
    r.review_id, p.product_sk, r.parent_asin,
    {{ bip_sha256("s.salt || '|' || r.user_id") }} as reviewer_sk,
    s.salt_version as reviewer_salt_version,
    cast(r.review_ts as date) as review_date, r.review_ts, r.rating, r.verified_purchase, r.helpful_vote, r.text_length
from {{ ref('silver_amazon_review') }} r
cross join {{ source('private', 'reviewer_salt') }} s
left join {{ ref('dim_product_amazon') }} p on p.parent_asin = r.parent_asin
