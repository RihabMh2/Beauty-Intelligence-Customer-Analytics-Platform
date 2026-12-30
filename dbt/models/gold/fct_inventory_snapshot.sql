-- grain: 1 row per product x store x day.
select
    i.snapshot_date, p.product_sk, i.parent_asin, st.store_sk, i.store_id,
    i.on_hand_qty, i.on_order_qty, i.is_stockout,
    i._source_system, i._generator_version, i._seed
from {{ ref('silver_syn_inventory') }} i
left join {{ ref('dim_product_amazon') }} p on p.parent_asin = i.parent_asin
left join {{ ref('dim_store') }} st on st.store_id = i.store_id and st.is_current
