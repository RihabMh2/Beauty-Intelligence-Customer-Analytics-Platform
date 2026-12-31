-- grain: 1 row per store x version (SCD2 from snap_store). store_sk = stable key; store_version_sk = version key.
select
    {{ bip_sk(['store_id', 'dbt_valid_from']) }} as store_version_sk,
    {{ bip_sk(['store_id']) }} as store_sk,
    store_id, store_name, country_code, city, store_type, opened_date,
    dbt_valid_from as valid_from, dbt_valid_to as valid_to, dbt_valid_to is null as is_current,
    -- first version is valid "since forever" so facts that pre-date the snapshot timestamp still resolve
    case when row_number() over (partition by store_id order by dbt_valid_from) = 1
         then cast('1900-01-01' as timestamp) else dbt_valid_from end as effective_from,
    _source_system, _generator_version, _seed
from {{ ref('snap_store') }}
