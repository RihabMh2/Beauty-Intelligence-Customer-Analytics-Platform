"""Reproduce the §3 barcode-match measurement from the gold layer (DuckDB).
  python scripts/validate_barcode_match.py /tmp/bip.duckdb
"""
import sys

import duckdb

c = duckdb.connect(sys.argv[1], read_only=True)
items, upc, matched, rows = c.execute("""
  select (select count(*) from silver.silver_amazon_item),
         (select count(*) from silver.silver_amazon_item where upc_raw is not null),
         (select count(distinct parent_asin) from gold.bridge_product_match),
         (select count(*) from gold.bridge_product_match)""").fetchone()
print(f"items={items} items_with_upc={upc} matched_items={matched} bridge_rows={rows}")
print(f"match rate: {matched/upc:.2%} of UPC items, {matched/items:.2%} of all items  (docs/architecture/01: 0.26% / 0.14%)")
