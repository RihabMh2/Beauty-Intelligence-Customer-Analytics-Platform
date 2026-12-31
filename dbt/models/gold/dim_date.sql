-- grain: 1 row per calendar day 2020-01-01..2030-12-31.
with spine as ({{ bip_date_spine('2020-01-01', '2030-12-31') }})
select
    cast({{ dbt.date_trunc('day', 'date_day') }} as date) as date_day,
    cast(extract(year from date_day) * 10000 + extract(month from date_day) * 100 + extract(day from date_day) as {{ dbt.type_int() }}) as date_key,
    extract(year from date_day) as year, extract(month from date_day) as month, extract(day from date_day) as day,
    extract(quarter from date_day) as quarter,
    {{ dbt.date_trunc('month', 'date_day') }} as month_start,
    {{ dbt.date_trunc('week', 'date_day') }} as week_start
from spine
