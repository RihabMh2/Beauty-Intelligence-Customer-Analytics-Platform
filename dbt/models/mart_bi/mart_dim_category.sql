-- grain: source x category. Includes the '-1' Unknown member. Visuals must filter on `source`.
{{ config(alias='dim_category') }}
select category_sk, source, category_name, source as data_origin from {{ ref('dim_category') }}
union all
select '-1', 'unknown', 'Unknown', 'unknown'
