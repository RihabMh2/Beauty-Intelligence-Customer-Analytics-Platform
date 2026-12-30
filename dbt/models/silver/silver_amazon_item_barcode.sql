-- grain: 1 row per (parent_asin, barcode_norm). details.UPC may hold several codes separated by space/comma.
-- Normalisation = digits only, leading zeros removed (same rule as tools/source_profiling/measure_barcode_match.py).
select distinct i.parent_asin, {{ bip_norm_barcode('tok') }} as barcode_norm
from {{ ref('silver_amazon_item') }} i,
     {{ bip_unnest(bip_regex_extract_all('i.upc_raw', '[^\\s,]+'), 'tok') }}
where i.upc_raw is not null and {{ bip_norm_barcode('tok') }} is not null
