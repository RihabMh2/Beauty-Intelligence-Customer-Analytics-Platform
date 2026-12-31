# Data model — T1 (bronze → silver → gold)

Scope: implementation of design `docs/architecture/02-architecture-design.md` §3–§5 and §7. Engine for local
verification: DuckDB (dbt-duckdb). Production engine: BigQuery (dbt-bigquery) — SQL goes through the dialect macros in
`dbt/macros/dialect.sql`; **the BigQuery path was parsed (`dbt parse`) but never compiled or run** (no credentials/project).

## 1. Layers and lineage

```
Amazon JSONL.gz ──ingestion/amazon──► GCS landing ─► bronze.amazon_reviews, bronze.amazon_meta ─┐
OBF full/delta ───ingestion/obf─────► GCS landing ─► bronze.obf_products, bronze.obf_full_codes ┼─► silver ─► gold
synthetic_gen (Parquet) ──load──────────────────────► bronze.syn_<table> ───────────────────────┘
helpers: bronze._ingest_ledger (idempotency, volumetry), bronze._quarantine (invalid JSON), private.reviewer_salt
```
Every bronze row: key columns + `_raw` (native JSON) + `_ingest_ts, _ingest_date, _source_file,
_source_last_modified, _source_system, _license, _load_kind`. Generated tables carry `_source_system`,
`_generator_version`, `_seed` as business columns plus `_data_origin='synthetic'` in bronze.

## 2. Silver (typed, deduplicated, normalised) — dataset `silver`
| Model | Grain / key | Rules |
| --- | --- | --- |
| silver_amazon_review | review_id = sha256(user_id\|asin\|parent_asin\|timestamp_ms) | `timestamp` (ms) → TIMESTAMP; exact duplicates removed (latest ingest wins). Measured on All_Beauty: 701,528 raw → 694,252 distinct (7,276 exact duplicates). `user_id`, free text tagged `pii_pseudonymous`. |
| silver_amazon_item | parent_asin | `details.Brand/UPC/Item Form/Skin Type/Hair Type/Scent/Item Volume/Manufacturer` extracted; `price` null when absent (81% in sample); brand = `details.Brand` else `store`; `brand_norm` = lowercase, accents stripped, non-alphanumerics → space; `brand_key` = `brand_norm` mapped through seed `brand_synonyms`. |
| silver_amazon_item_barcode | (parent_asin, barcode_norm) | `details.UPC` split on whitespace/comma; digits only, leading zeros removed. |
| silver_obf_product | code | latest `last_modified_t` per code; `brand_norm` from first element of `brands`; `is_deleted` = absent from latest full export **and** last modified before that export; `change_ts` feeds the SCD2 snapshot. |
| silver_syn_* (8) | see §4 | latest generation only; typed pass-through. |

## 3. Gold (star) — dataset `gold`, snapshots in `snapshots`
| Table | Grain | Keys | Notes |
| --- | --- | --- | --- |
| dim_brand | brand_key | `brand_sk` = sha256(brand_key) | Pivot Amazon↔OBF. Local: 40,078 brands, 1,644 present in both sources. |
| dim_category | (source, category_name) | `category_sk` | Amazon `main_category`; OBF first `categories_tags`. No cross-source hierarchy (Amazon `categories` is empty on All_Beauty) — follow-up. |
| dim_product_amazon | parent_asin | `product_sk` | → `brand_sk`, `category_sk`. |
| dim_product_obf | code × version (SCD2) | `product_obf_version_sk`, `product_obf_sk` | from `snap_obf_product`; deleted products keep history, last live version closed. ODbL: attribution required. |
| bridge_product_match | (parent_asin, obf_code) | `product_sk`, `product_obf_sk` | barcode exact; `match_confidence='high'`. |
| dim_store / dim_promotion | id × version (SCD2) | `*_version_sk` (point-in-time), `store_sk`/`promotion_sk` (stable) | first version has `effective_from=1900-01-01` so older facts resolve. |
| dim_customer | customer_id | `customer_sk` | generated; `email`, `phone` = `pii_direct`; `birth_year` = `pii_pseudonymous`. |
| dim_date | day | `date_day`, `date_key` | 2020-01-01…2030-12-31. |
| fct_review | review_id | `product_sk`, `reviewer_sk` | `reviewer_sk = sha256(salt‖'\|'‖user_id)`; salt row in `private.reviewer_salt` (value injected from Secret Manager by `ingestion.common.salt`; never in code, SQL text, logs). `reviewer_salt_version` allows rotation. |
| fct_order_line | (order_id, line_no) | `customer_sk`, `product_sk`, `store_version_sk` | partition `order_date`, cluster `product_sk, store_version_sk, customer_sk` on BigQuery. |
| fct_inventory_snapshot | product × store × day | | |
| fct_price_history | product × price version | | SCD2 (`valid_from` incl., `valid_to` excl., null = current). `snap_product_price` additionally captures price changes across runs. |
| fct_promotion_exposure | product × promotion × active day | | |

Snapshots (SCD2, dbt): `snap_obf_product` (timestamp on `change_ts`), `snap_store`, `snap_promotion` (timestamp on
`updated_at`), `snap_product_price` (check on `price`).

## 3b. Mart (`mart_bi`, suffix `_dev`/`_prod` via `--vars '{dataset_suffix: _dev}'`) — what Power BI reads
15 tables, one per dbt model `dbt/models/mart_bi/mart_<name>.sql` (alias `<name>`): dim_date, dim_brand, dim_category, dim_product, dim_obf_product,
fct_obf_label_summary, dim_store, dim_promotion, dim_customer_segment, fct_sales_line, fct_review_daily, fct_inventory_daily, fct_price_history,
fct_promo_exposure, data_reliability. Grain, keys and lineage per table: `dbt/models/mart_bi/schema.yml` and `bi/powerbi-model.md` §2.
Rules: no reviewer_sk / review_id / customer_id / email / phone / birth_year / home_store_id / ingredients_text / upc_raw (enforced by
`dbt/tests/assert_mart_bi_no_individual_columns.sql`); reviews aggregated to product×day×rating; every table has `data_origin`
(amazon | obf | synthetic | calendar | amazon+obf | unknown); dimensions have a `-1` Unknown member that facts map null FKs to.

## 4. Provenance of generated data
Generator `synthetic_gen/generate.py` (version `GENERATOR_VERSION`, PCG64 seeded via `SeedSequence(seed).spawn`).
Same `seed` + params + input product list ⇒ byte-identical Parquet (SHA-256 in `_manifest.json`, no wall-clock values).
Tables: customers, stores, orders, order_items, inventory, promotions, promotion_products (scope helper, 8th table),
product_price_history. Every row: `_source_system='synthetic_generator'`, `_generator_version`, `_seed`.
* Products = top `catalog_size` Amazon silver items by `rating_number`; list price = Amazon `price` when present, else a
  seeded log-normal draw (≈81% of All_Beauty items have no price). Currency `EUR` is a modelling choice.
* Customers: id `C0000001…`, e-mail on reserved `.invalid` domain, placeholder phone, no names. **Never linked to
  Amazon `user_id`.** Amazon reviews and generated orders have no real correlation (risk R5).
* Defaults (`Params`): seed 42, 200,000 customers, 2,000,000 orders, 50 stores (measured: 4.9 s, 1.6 GB RSS, 55 MB
  Parquet, 4.4 M order lines). Local dev uses 5,000 / 50,000 / 10.
* Limits (R8): distributions are simple (zipf-like popularity, Poisson basket size, Q4 uplift); not calibrated.

## 5. Tests (§7)
dbt: unique/not_null on every key, relationships (facts→dims, silver FKs), `accepted_values` rating 1–5, source
freshness (OBF, synthetic), singular tests — order_total = Σ lines, discount ≤ gross, every order has lines, volume vs
previous full load (±30%, var `volume_tolerance`), quarantine ≤ 0.1% (var `quarantine_max_ratio`), reviewer hash ≠ user_id.
pytest: generator determinism/provenance/referential integrity, policy-tag completeness for PII columns, no salt in repo,
and a tiny end-to-end (ingestion via local HTTP → dbt build → idempotence, deletion flag, SCD2, bridge).
