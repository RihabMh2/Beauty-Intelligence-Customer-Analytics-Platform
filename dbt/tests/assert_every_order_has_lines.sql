select o.order_id from {{ ref('silver_syn_orders') }} o
left join {{ ref('silver_syn_order_items') }} l using (order_id) where l.order_id is null
