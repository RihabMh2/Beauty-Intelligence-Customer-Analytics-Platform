-- grain: 1 row per (amazon parent_asin, obf code) matched on exact normalised barcode. confidence is always
-- 'high' (exact key); everything else stays unmatched by design (D5, measured 0.26% on All_Beauty).
select
    p.product_sk, p.parent_asin, o.product_obf_sk, o.code as obf_code, bc.barcode_norm,
    'barcode_exact' as match_type, 'high' as match_confidence
from {{ ref('silver_amazon_item_barcode') }} bc
join {{ ref('dim_product_amazon') }} p on p.parent_asin = bc.parent_asin
join {{ ref('dim_product_obf') }} o on o.barcode_norm = bc.barcode_norm and o.is_current
group by 1, 2, 3, 4, 5
