-- grain: 1 row per product x promotion x day the promotion is active (product in scope).
select
    d.date_day as exposure_date, p.product_sk, pp.parent_asin, pr.promotion_sk, pr.promotion_id,
    pr.discount_pct, pr._source_system, pr._generator_version, pr._seed
from {{ ref('silver_syn_promotion_products') }} pp
join {{ ref('dim_promotion') }} pr on pr.promotion_id = pp.promotion_id and pr.is_current
join {{ ref('dim_date') }} d on d.date_day between pr.start_date and pr.end_date
left join {{ ref('dim_product_amazon') }} p on p.parent_asin = pp.parent_asin
