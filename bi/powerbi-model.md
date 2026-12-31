# Power BI semantic model — specification

Status: draft v1 (T4 / RIH-6). **Not built in Power BI Desktop** (Linux host, Desktop is Windows-only). No TMDL/PBIP files are produced yet; this document is the build spec. A person on Windows must create the PBIP from it, refresh and check visually (§9).

## 1. `mart_bi` status
`mart_bi` is built by dbt (`dbt/models/mart_bi/`, RIH-11), materialised as **tables** (no authorized views needed: `sa-powerbi` has no access to gold; Import refresh scans small tables). dbt model names are `mart_<table>` with `alias` = the table names below (dbt requires unique model names). Dataset = `mart_bi` + `--vars '{dataset_suffix: _dev}'` / `_prod`. Gold tables must not be read by Power BI directly (IAM); PII/pseudonymous columns are removed in the mart. Deviations from the contract below, as built: `sec_user_scope` not built (RLS off in v1); `data_reliability` has no `tests_run`/`tests_failed` (dbt results are not queryable from a model; follow-up) and `data_origin` is `calendar` for `dim_date`, `amazon+obf` for brands in both sources; `fct_inventory_daily` keeps the last `mart_inventory_days` (default 90) days; `dim_*` carry a `-1` Unknown member.

## 2. `mart_bi` contract (tables Power BI will import)
Rule: only these tables; no `reviewer_sk`, `user_id`, `email`, `phone`, review text, `birth_year`, `home_store_id`, ingredients free text beyond OBF public fields. Naming = gold name unless stated. Every table carries `data_origin` (`amazon` | `obf` | `synthetic`).

| mart_bi table | Built from (gold) | Grain | Columns exposed (summary) | Change vs gold |
| --- | --- | --- | --- | --- |
| `dim_date` | dim_date | day | date_day (PK), date_key, year, quarter, month, month_name, month_start, week_start, + `year_month` text | add month_name |
| `dim_brand` | dim_brand | brand | brand_sk (PK), brand_key, brand_name, in_amazon, in_obf, amazon_item_count, obf_product_count | none |
| `dim_category` | dim_category | source×category | category_sk (PK), source, category_name | none |
| `dim_product` | dim_product_amazon + bridge | parent_asin | product_sk (PK), parent_asin, title, brand_sk, category_sk, list_price, average_rating, rating_number, has_barcode, **has_obf_match**, skin_type, hair_type, item_form, scent, item_volume | add `has_obf_match` (exists in bridge); drop upc_raw, manufacturer optional |
| `dim_obf_product` | dim_product_obf (current only) | OBF code | product_obf_sk (PK), code, product_name, brand_sk, category_sk, quantity, `is_vegan/is_organic/is_cruelty_free…` flags derived from labels_tags | **current versions only** (is_current), no ingredients_text |
| `fct_obf_label_summary` | dim_product_obf | label × category × brand | label, category_sk, brand_sk, product_count | new aggregate (T05) |
| `dim_store` | dim_store | store_sk (current) | store_sk (PK), store_id, store_name, country_code, city, store_type, opened_date | current version only; **see Q1** (SCD2 attributes) |
| `dim_promotion` | dim_promotion | promotion_sk (current) | promotion_sk (PK), promotion_id, name, type, discount_pct, start_date, end_date | current only |
| `dim_customer_segment` | dim_customer | customer_sk | customer_sk (PK), country_code, loyalty_tier, marketing_opt_in, signup_year, **age_band** | PII removed; birth_year → age_band (≥10-year bands) |
| `fct_sales_line` | fct_order_line | order line | order_id, line_no, order_date, order_status, channel, customer_sk, product_sk, store_sk, quantity, unit_price, discount_amount, gross_amount, net_amount, **on_promo** (0/1) | store_sk resolved point-in-time in mart |
| `fct_review_daily` | fct_review | product × review_date × rating | product_sk, review_date, rating, review_count, verified_count, helpful_vote_sum, text_length_sum | **aggregated; reviewer_sk dropped** |
| `fct_inventory_daily` | fct_inventory_snapshot | product × store × day | snapshot_date, product_sk, store_sk, on_hand_qty, on_order_qty, stockout_flag (0/1) | rename flag |
| `fct_price_history` | fct_price_history | product × version | product_sk, valid_from, valid_to, price, prev_price, currency | add prev_price |
| `fct_promo_exposure` | fct_promotion_exposure | product × promo × day | exposure_date, product_sk, promotion_sk, discount_pct | |
| `data_reliability` | dbt run results, `_ingest_ledger`, source freshness | source-table × run | source_system, table_name, run_ts, loaded_at, row_count, prev_row_count, quarantined_rows, tests_run, tests_failed | **new** |
| `sec_user_scope` (only if RLS used) | manual / IdP export | user × country | user_principal_name, country_code | **new**, no personal data beyond UPN, owned by IT |

Grains are chosen so a missing/NULL FK in facts (`product_sk` null for unmatched ASIN) lands on a member `-1 Unknown` of the dimension (**request**: mart adds the unknown member rather than Power BI hiding the row).

## 3. Star schema and relationships
Multiple facts around shared conformed dimensions. All relationships: many-to-one, single direction (dimension → fact), integer/string surrogate keys. `dim_date` is marked as date table (`date_day`).

```
dim_date ──(active)── fct_sales_line.order_date
         ──(inactive)  fct_review_daily.review_date | fct_inventory_daily.snapshot_date
         ──(active)── fct_promo_exposure.exposure_date | fct_price_history.valid_from (inactive for valid_to)
dim_brand ─┬─ dim_product ─┬─ fct_sales_line.product_sk
           │               ├─ fct_review_daily.product_sk
           │               ├─ fct_inventory_daily.product_sk
           │               ├─ fct_price_history.product_sk
           │               └─ fct_promo_exposure.product_sk
           ├─ dim_obf_product (brand_sk)         ← brand is the only cross-source path
           └─ fct_obf_label_summary.brand_sk
dim_category ─ dim_product.category_sk, dim_obf_product.category_sk, fct_obf_label_summary.category_sk
dim_store ─ fct_sales_line.store_sk, fct_inventory_daily.store_sk
dim_customer_segment ─ fct_sales_line.customer_sk
dim_promotion ─ fct_promo_exposure.promotion_sk
```
Rules
* `dim_date` has one active relationship per fact; the others are inactive and activated with `USERELATIONSHIP` in measures. Each fact uses its own date role; the report **never** puts review and sales measures on the same date axis (R5, KPI rule 3).
* `dim_category` is related to both products tables; because it is source-specific (`source` column), every category visual must filter `source` (the report page fixes it).
* **No relationship between `dim_product` and `dim_obf_product`** (0.26 % match). They meet only through `dim_brand`. Brand-level cross visuals use measures from both sides on the brand axis; ambiguous paths avoided by keeping `dim_obf_product → dim_brand` as the only link (no bidirectional filter).
* Bidirectional filtering is not used. Slicers on `dim_store.country_code` filter sales and stock only; the page states reviews are not store-related.
* Hide all key columns (`*_sk`) and fact columns used only through measures; set `Summarize By = None` on all numerics.

## 4. Storage mode: Import (decision)
| Option | Pros | Cons | Decision |
| --- | --- | --- | --- |
| **Import** | Fast visuals; BigQuery cost = one scheduled refresh scan; works with aggregated `fct_review_daily`; marts ready at 07:00 so refresh ~07:30 | Dataset size limits; refresh latency (data is daily-grain anyway) | **Chosen for all tables** |
| DirectQuery | Near-real-time | Every visual = BigQuery query cost (design §9 flags DQ as a cost risk); slower; DAX restrictions | Rejected |
| Composite / dual | Dims Dual, big facts DQ | Complexity | Only if a table exceeds the limit (§4.1) |

### 4.1 Size and refresh
* Estimates (*estimates*, from generator defaults: 4.4 M order lines, 55 MB Parquet; 694 k Amazon reviews pre-aggregation): `fct_sales_line` 4.4 M rows, `fct_review_daily` well below 694 k rows (aggregated), `fct_inventory_daily` = products × 50 stores × days → **can reach hundreds of millions** if the full catalogue is stocked daily. Mitigation, to be decided with Data Engineer: (a) weekly snapshots in the mart, or (b) restrict to the generator's `catalog_size` and the last 90 days, plus incremental refresh on `snapshot_date`.
* Incremental refresh: `fct_sales_line` on `order_date` (store 3 years, refresh 7 days), `fct_inventory_daily` on `snapshot_date` (store 90 days, refresh 3 days). Others full refresh. Needs partition-filter parameters `RangeStart`/`RangeEnd`.
* Beauty_and_Personal_Care (23.9 M reviews): even aggregated daily, keep monthly aggregation if `fct_review_daily` > ~5 M rows.
* Power Query: BigQuery connector, one `Source` query per table with `SELECT` list of columns only (query folding preserved), no transformations beyond type setting; credentials = service account `sa-powerbi` via gateway/cloud connection (DataOps). Maximum bytes billed quota already set on `sa-powerbi` (design §9).

## 5. Row-level security
Not mandatory for analyses (no individual-level data is in the model). Design offered because the architecture mentions "RLS par pays/magasin si besoin":
* **Role `CountryScope`** (dynamic): table filter on `sec_user_scope`: `[user_principal_name] = USERPRINCIPALNAME()`; relationship `sec_user_scope.country_code → dim_store.country_code` (one-to-many, **bidirectional enabled only for RLS**, "apply security filter in both directions"). Effect: sales and stock restricted to the user's countries.
* Reviews, OBF, prices and promotions (not store-bound) are **not** restricted — document it; if they must be, a role `Reviews=false` is not possible, so such users should be given a separate report.
* Test: "View as" roles with two UPNs (QC task). Admins/workspace Contributors bypass RLS — state in DataOps handoff; only Viewers and app audiences are restricted.
* Default decision: **RLS not enabled in v1**, role defined but unassigned, until the user confirms need (Q2).

## 6. DAX measures
Convention: display folder per domain; format strings given. `'dim_date'[date_day]` used for time intelligence. Dates relative to **data**, not `TODAY()`.

### 6.1 Helpers
```dax
Last Review Date = CALCULATE(MAX(fct_review_daily[review_date]), ALL(fct_review_daily))
Last Sales Date  = CALCULATE(MAX(fct_sales_line[order_date]), ALL(fct_sales_line))
Last Stock Date  = CALCULATE(MAX(fct_inventory_daily[snapshot_date]), ALL(fct_inventory_daily))
Min Reviews Threshold = SELECTEDVALUE('Param Min Reviews'[Value], 30)   -- what-if table
```
### 6.2 Reviews (folder `Reviews`)
```dax
Reviews = SUM(fct_review_daily[review_count])                                  -- #,0
Avg Rating = DIVIDE(SUMX(fct_review_daily, fct_review_daily[rating] * fct_review_daily[review_count]), [Reviews])
Positive Reviews = CALCULATE([Reviews], fct_review_daily[rating] >= 4)
Negative Reviews = CALCULATE([Reviews], fct_review_daily[rating] <= 2)
% Positive = DIVIDE([Positive Reviews], [Reviews])                              -- 0.0%
% Negative = DIVIDE([Negative Reviews], [Reviews])
Satisfaction Index = [% Positive] - [% Negative]                               -- +0.0%;-0.0%
% Verified = DIVIDE(SUM(fct_review_daily[verified_count]), [Reviews])
Helpful Votes per Review = DIVIDE(SUM(fct_review_daily[helpful_vote_sum]), [Reviews])
Avg Review Length = DIVIDE(SUM(fct_review_daily[text_length_sum]), [Reviews])
Reviewed Products = DISTINCTCOUNT(fct_review_daily[product_sk])
Avg Rating (min volume) = IF([Reviews] >= [Min Reviews Threshold], [Avg Rating])
Avg Rating PY = CALCULATE([Avg Rating], SAMEPERIODLASTYEAR('dim_date'[date_day]))   -- uses active relationship? see note
Rating YoY = IF(ISBLANK([Avg Rating PY]), BLANK(), [Avg Rating] - [Avg Rating PY])
Reviews L12M = CALCULATE([Reviews], DATESINPERIOD('dim_date'[date_day], [Last Review Date], -12, MONTH), USERELATIONSHIP('dim_date'[date_day], fct_review_daily[review_date]))
Reviews P12M = CALCULATE([Reviews], DATESINPERIOD('dim_date'[date_day], EDATE([Last Review Date], -12), -12, MONTH), USERELATIONSHIP('dim_date'[date_day], fct_review_daily[review_date]))
Brand Momentum = DIVIDE([Reviews L12M], [Reviews P12M]) - 1
Review Share of Category = DIVIDE([Reviews], CALCULATE([Reviews], ALL(dim_category)))
```
Note: **every measure on `fct_review_daily` wraps its date logic in `USERELATIONSHIP`** because its date relationship is inactive. Simplest implementation: define `Reviews` as `CALCULATE(SUM(...), USERELATIONSHIP('dim_date'[date_day], fct_review_daily[review_date]))` and build the others on `[Reviews]` so the role is activated once; the snippets above show the intent and must be consolidated that way when built.

### 6.3 Sales (folder `Sales (generated)`)
```dax
Gross Sales = SUM(fct_sales_line[gross_amount])                                -- #,0.00 "€"
Discount = SUM(fct_sales_line[discount_amount])
Net Sales = SUM(fct_sales_line[net_amount])
Orders = DISTINCTCOUNT(fct_sales_line[order_id])
Units = SUM(fct_sales_line[quantity])
AOV = DIVIDE([Net Sales], [Orders])
Units per Order = DIVIDE([Units], [Orders])
Discount Rate = DIVIDE([Discount], [Gross Sales])
Active Customers = DISTINCTCOUNT(fct_sales_line[customer_sk])
Repeat Customer Rate =
VAR cust = VALUES(fct_sales_line[customer_sk])
VAR repeaters = FILTER(cust, CALCULATE(DISTINCTCOUNT(fct_sales_line[order_id])) >= 2)
RETURN DIVIDE(COUNTROWS(repeaters), COUNTROWS(cust))
Net Sales PY = CALCULATE([Net Sales], SAMEPERIODLASTYEAR('dim_date'[date_day]))
Net Sales YoY % = DIVIDE([Net Sales] - [Net Sales PY], [Net Sales PY])
Net Sales PM = CALCULATE([Net Sales], DATEADD('dim_date'[date_day], -1, MONTH))
Net Sales MoM % = DIVIDE([Net Sales] - [Net Sales PM], [Net Sales PM])
Net Sales YTD = TOTALYTD([Net Sales], 'dim_date'[date_day])
Product Net Sales Rank = RANKX(ALL(dim_product[product_sk]), [Net Sales], , DESC, DENSE)
Top 10% Revenue Share =
VAR n = COUNTROWS(ALL(dim_product[product_sk]))
RETURN DIVIDE(SUMX(TOPN(ROUNDUP(n*0.1,0), ALL(dim_product[product_sk]), [Net Sales]), [Net Sales]), CALCULATE([Net Sales], ALL(dim_product)))
```
Valid-status filter: apply as a **report/page filter** on `order_status`, not in each measure (keeps Gross = Net + Discount).

### 6.4 Stock (folder `Stock (generated)`)
```dax
On Hand = CALCULATE(SUM(fct_inventory_daily[on_hand_qty]), LASTDATE(fct_inventory_daily[snapshot_date]))   -- semi-additive; activate date role as in §6.2
On Order = CALCULATE(SUM(fct_inventory_daily[on_order_qty]), LASTDATE(fct_inventory_daily[snapshot_date]))
Stockout Rate = DIVIDE(SUM(fct_inventory_daily[stockout_flag]), COUNTROWS(fct_inventory_daily))
Availability Rate = 1 - [Stockout Rate]
Avg Daily Units 28d = DIVIDE(CALCULATE([Units], DATESINPERIOD('dim_date'[date_day], [Last Sales Date], -28, DAY)), 28)
Stock Cover Days = IF([Avg Daily Units 28d] > 0, DIVIDE([On Hand], [Avg Daily Units 28d]))
Products Out of Stock = CALCULATE(DISTINCTCOUNT(fct_inventory_daily[product_sk]), fct_inventory_daily[stockout_flag] = 1, LASTDATE(fct_inventory_daily[snapshot_date]))
```
`LASTDATE` is evaluated per fact date column; if the generator's last stock date lags the last sales date, cover is skewed — QC to check.

### 6.5 Prices & promotions (folder `Pricing (generated)`)
```dax
Price Changes = CALCULATE(COUNTROWS(fct_price_history), USERELATIONSHIP('dim_date'[date_day], fct_price_history[valid_from]))
Avg Price Change % = AVERAGEX(FILTER(fct_price_history, NOT ISBLANK(fct_price_history[prev_price])), DIVIDE(fct_price_history[price], fct_price_history[prev_price]) - 1)
Current Price = CALCULATE(MAX(fct_price_history[price]), FILTER(fct_price_history, ISBLANK(fct_price_history[valid_to])))
Realised Price Ratio = DIVIDE([Net Sales], [Gross Sales])
Active Promotions = DISTINCTCOUNT(fct_promo_exposure[promotion_sk])
Promoted Product-Days = COUNTROWS(fct_promo_exposure)
Net Sales on Promo = CALCULATE([Net Sales], fct_sales_line[on_promo] = 1)
Promo Sales Share = DIVIDE([Net Sales on Promo], [Net Sales])
Promo Uplift =                                   -- per product-day, promoted vs non-promoted
VAR dp = CALCULATE(DISTINCTCOUNT(fct_sales_line[order_date]), fct_sales_line[on_promo] = 1)
VAR dn = CALCULATE(DISTINCTCOUNT(fct_sales_line[order_date]), fct_sales_line[on_promo] = 0)
RETURN DIVIDE(DIVIDE([Net Sales on Promo], dp), DIVIDE(CALCULATE([Net Sales], fct_sales_line[on_promo] = 0), dn)) - 1
Priced Item Coverage = DIVIDE(COUNTROWS(FILTER(dim_product, NOT ISBLANK(dim_product[list_price]))), COUNTROWS(dim_product))
Avg List Price (Amazon) = AVERAGE(dim_product[list_price])
```
### 6.6 Catalogue & trends
```dax
Amazon Products = DISTINCTCOUNT(dim_product[parent_asin])
OBF Products = DISTINCTCOUNT(dim_obf_product[code])
Brands = COUNTROWS(dim_brand)
Brands in Both Sources = CALCULATE(COUNTROWS(dim_brand), dim_brand[in_amazon] = TRUE(), dim_brand[in_obf] = TRUE())
Brand Cross-Source Coverage = DIVIDE([Brands in Both Sources], CALCULATE(COUNTROWS(dim_brand), dim_brand[in_amazon] = TRUE()))
Product Match Rate = DIVIDE(CALCULATE(COUNTROWS(dim_product), dim_product[has_obf_match] = TRUE()), CALCULATE(COUNTROWS(dim_product), dim_product[has_barcode] = TRUE()))
OBF Label Products = SUM(fct_obf_label_summary[product_count])
OBF Label Prevalence = DIVIDE([OBF Label Products], [OBF Products])
```
### 6.7 Reliability & labels
```dax
Hours Since Load = DATEDIFF(MAX(data_reliability[loaded_at]), NOW(), HOUR)
Quarantine Ratio = DIVIDE(SUM(data_reliability[quarantined_rows]), SUM(data_reliability[row_count]))
Row Count Drift = DIVIDE(SUM(data_reliability[row_count]), SUM(data_reliability[prev_row_count])) - 1
Test Pass Rate = DIVIDE(SUM(data_reliability[tests_run]) - SUM(data_reliability[tests_failed]), SUM(data_reliability[tests_run]))
Data Origin Banner = IF(CALCULATE(COUNTROWS(fct_sales_line)) > 0 || ISFILTERED(dim_store), "GENERATED DATA — synthetic, not real", "")
ODbL Attribution = "Contains data from Open Beauty Facts, available under the Open Database License."
```
`ODbL Attribution` is a measure (card in the footer, bound to every page via the shared page template) so the text is maintained in one place.

## 7. Governance and hygiene
* Display folders as above; descriptions on every measure (copy KPI IDs from `kpi-catalog.md`: field "KPI ID" in the description).
* No calculated columns on facts; no `FORMAT` inside base measures; units in format strings.
* Naming: dimension `dim_*`, facts `fct_*` as in mart (no renaming → traceability to dbt).
* Sensitivity label: *Internal*; dataset certified only after QC sign-off.
* Endorsement/lineage: dataset sourced solely from `mart_bi` (verify in Lineage view).

## 8. Performance
Import + single-direction star + integer/hash-string keys; aggregated review fact; hide unused columns; disable Auto date/time; check with Performance Analyzer and DAX Studio on `Repeat Customer Rate`, `Top 10% Revenue Share` (iterators) — measures not tested here.

## 9. What a person must still do (not done here)
1. Windows: create PBIP from this spec (or have TMDL generated), connect to `mart_bi` once built, refresh.
2. Check relationships (esp. inactive date roles), measure values vs QC reference SQL, visual layout, RLS "View as".
3. DataOps: gateway or cloud connection with `sa-powerbi`, workspace, refresh schedule ≈07:30 Europe/Paris, incremental refresh policy.

## 10. Questions / dependencies
* **Dep-1 (Data Engineer)**: build `mart_bi` per §2 (new dbt models + dataset grants); unknown member `-1`; `on_promo`; `has_obf_match`; `prev_price`; `data_reliability`; inventory volume decision.
* **Q1**: Store attributes — current vs point-in-time? Default: `store_sk` of the order's version resolved in mart; dim shows current version only.
* **Q2**: Is RLS (country/store) needed in v1? Default: no.
* **Q3**: Valid order statuses/channel list (read from generator).
* **Q4**: Include Beauty_and_Personal_Care in the model? Default: All_Beauty only.
