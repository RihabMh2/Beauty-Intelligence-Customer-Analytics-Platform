-- grain: order line (order_id, line_no). Generated data. store_sk resolved point-in-time in gold; on_promo = product was in an
-- active promotion on order_date. Null FKs map to the '-1' member.
{{ config(alias='fct_sales_line',
    partition_by={'field': 'order_date', 'data_type': 'date'} if target.type == 'bigquery' else none,
    cluster_by=['product_sk', 'store_sk'] if target.type == 'bigquery' else none) }}
select
    l.order_id, l.line_no, l.order_date, l.order_status, l.channel,
    coalesce(l.customer_sk, '-1') as customer_sk, coalesce(l.product_sk, '-1') as product_sk, coalesce(l.store_sk, '-1') as store_sk,
    l.quantity, l.unit_price, l.discount_amount, l.gross_amount, l.net_amount,
    case when exists (select 1 from {{ ref('fct_promotion_exposure') }} e
                      where e.parent_asin = l.parent_asin and e.exposure_date = l.order_date) then 1 else 0 end as on_promo,
    'synthetic' as data_origin
from {{ ref('fct_order_line') }} l
