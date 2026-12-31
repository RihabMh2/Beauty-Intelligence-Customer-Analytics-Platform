-- grain: 1 row per promotion x version (SCD2 from snap_promotion).
select
    {{ bip_sk(['promotion_id', 'dbt_valid_from']) }} as promotion_version_sk,
    {{ bip_sk(['promotion_id']) }} as promotion_sk,
    promotion_id, promotion_name, promotion_type, discount_pct, start_date, end_date,
    dbt_valid_from as valid_from, dbt_valid_to as valid_to, dbt_valid_to is null as is_current,
    _source_system, _generator_version, _seed
from {{ ref('snap_promotion') }}
