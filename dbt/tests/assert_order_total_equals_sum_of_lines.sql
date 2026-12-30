-- §7: order_total = sum(lines.net_amount) (tolerance 1 cent for float rounding)
select o.order_id, o.order_total, l.line_total
from {{ ref('silver_syn_orders') }} o
join (select order_id, sum(net_amount) as line_total from {{ ref('silver_syn_order_items') }} group by 1) l using (order_id)
where abs(o.order_total - l.line_total) > 0.01
