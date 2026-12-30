-- grain: product x price version (valid_to exclusive, null = current). prev_price = previous version's price.
{{ config(alias='fct_price_history') }}
select
    coalesce(product_sk, '-1') as product_sk, valid_from, valid_to, price,
    lag(price) over (partition by parent_asin order by valid_from) as prev_price,
    currency, 'synthetic' as data_origin
from {{ ref('fct_price_history') }}
