select order_id, line_no from {{ ref('fct_order_line') }}
where discount_amount < 0 or discount_amount > gross_amount + 0.01 or quantity < 1
