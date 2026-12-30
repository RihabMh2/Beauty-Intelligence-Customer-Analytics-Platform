-- grain: 1 row per product x price version (SCD2: valid_from / valid_to, valid_to exclusive, null = current).
select
    p.product_sk, h.parent_asin, h.valid_from,
    lead(h.valid_from) over (partition by h.parent_asin order by h.valid_from) as valid_to,
    lead(h.valid_from) over (partition by h.parent_asin order by h.valid_from) is null as is_current,
    h.price, h.currency, h._source_system, h._generator_version, h._seed
from {{ ref('silver_syn_product_price_history') }} h
left join {{ ref('dim_product_amazon') }} p on p.parent_asin = h.parent_asin
