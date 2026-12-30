-- grain: 1 row per order line (order_id, line_no). Partition by order_date / cluster by product_sk, store_sk on BigQuery.
{{ config(
    partition_by={'field': 'order_date', 'data_type': 'date'} if target.type == 'bigquery' else none,
    cluster_by=['product_sk', 'store_version_sk', 'customer_sk'] if target.type == 'bigquery' else none) }}
select
    l.order_id, l.line_no, o.order_status, o.channel,
    cast(o.order_ts as date) as order_date, o.order_ts,
    c.customer_sk, p.product_sk, l.parent_asin, st.store_version_sk, st.store_sk,
    l.quantity, l.unit_price, l.discount_pct, l.discount_amount, l.net_amount,
    round(l.unit_price * l.quantity, 2) as gross_amount,
    l._source_system, l._generator_version, l._seed
from {{ ref('silver_syn_order_items') }} l
join {{ ref('silver_syn_orders') }} o on o.order_id = l.order_id
left join {{ ref('dim_customer') }} c on c.customer_id = o.customer_id
left join {{ ref('dim_product_amazon') }} p on p.parent_asin = l.parent_asin
left join {{ ref('dim_store') }} st on st.store_id = o.store_id and o.order_ts >= st.effective_from
    and (st.valid_to is null or o.order_ts < st.valid_to)
