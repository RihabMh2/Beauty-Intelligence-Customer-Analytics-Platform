-- grain: 1 row per parent_asin: latest price version in the generated price history.
select parent_asin, price, currency, valid_from
from {{ ref('silver_syn_product_price_history') }}
where true
qualify row_number() over (partition by parent_asin order by valid_from desc) = 1
