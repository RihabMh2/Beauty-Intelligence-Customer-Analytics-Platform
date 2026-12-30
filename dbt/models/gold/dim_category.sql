-- grain: 1 row per (source, category_name). Amazon: main_category (details of categories[] is empty on All_Beauty);
-- OBF: first categories_tags element. Cross-source hierarchy mapping is a documented follow-up (see docs/data-model.md).
select {{ bip_sk(["source", "category_name"]) }} as category_sk, source, category_name
from (
    select distinct 'amazon' as source, main_category as category_name from {{ ref('silver_amazon_item') }} where main_category is not null
    union all
    select distinct 'obf' as source, top_category_tag as category_name from {{ ref('silver_obf_product') }}
    where not is_deleted and top_category_tag is not null
) c
