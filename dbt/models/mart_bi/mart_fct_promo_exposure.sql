-- grain: product x promotion x day.
{{ config(alias='fct_promo_exposure') }}
select exposure_date, coalesce(product_sk, '-1') as product_sk, promotion_sk, discount_pct, 'synthetic' as data_origin
from {{ ref('fct_promotion_exposure') }}
