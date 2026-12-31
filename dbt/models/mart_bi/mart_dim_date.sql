-- grain: day. Calendar reference data (no source system). Adds year_month / month_name for Power BI.
{{ config(alias='dim_date') }}
select
    date_day, date_key, year, quarter, month, month_name, month_start, week_start,
    cast(year as {{ dbt.type_string() }}) || '-' || lpad(cast(month as {{ dbt.type_string() }}), 2, '0') as year_month,
    'calendar' as data_origin
from (
    select d.*,
        case month when 1 then 'January' when 2 then 'February' when 3 then 'March' when 4 then 'April' when 5 then 'May'
             when 6 then 'June' when 7 then 'July' when 8 then 'August' when 9 then 'September' when 10 then 'October'
             when 11 then 'November' else 'December' end as month_name
    from {{ ref('dim_date') }} d
) x
