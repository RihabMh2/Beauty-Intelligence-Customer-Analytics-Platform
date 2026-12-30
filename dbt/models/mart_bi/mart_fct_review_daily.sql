-- grain: product x review_date x rating. Aggregated from gold.fct_review: reviewer_sk, review_id and text are NOT exposed.
{{ config(alias='fct_review_daily') }}
select
    coalesce(product_sk, '-1') as product_sk, review_date, rating,
    count(*) as review_count,
    sum(case when verified_purchase then 1 else 0 end) as verified_count,
    sum(helpful_vote) as helpful_vote_sum,
    sum(text_length) as text_length_sum,
    'amazon' as data_origin
from {{ ref('fct_review') }}
group by 1, 2, 3
