-- grain: product x store x day, last `mart_inventory_days` days (default 90) of generated snapshots (volume control, see
-- bi/powerbi-model.md §4.1). Set --vars '{mart_inventory_days: 100000}' for full history.
{{ config(alias='fct_inventory_daily') }}
with bounds as (select max(snapshot_date) as max_date from {{ ref('fct_inventory_snapshot') }})
select
    i.snapshot_date, coalesce(i.product_sk, '-1') as product_sk, coalesce(i.store_sk, '-1') as store_sk,
    i.on_hand_qty, i.on_order_qty, case when i.is_stockout then 1 else 0 end as stockout_flag,
    'synthetic' as data_origin
from {{ ref('fct_inventory_snapshot') }} i cross join bounds b
where {{ dbt.datediff('i.snapshot_date', 'b.max_date', 'day') }} < {{ var('mart_inventory_days', 90) }}
