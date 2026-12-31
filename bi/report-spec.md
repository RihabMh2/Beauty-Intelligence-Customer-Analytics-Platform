# Report specification — "Beauty Intelligence"

Status: draft v1 (T4 / RIH-6). Page-by-page spec; no .pbix/PBIP built (see `powerbi-model.md` §9). Measures = names in `powerbi-model.md` §6; KPI IDs = `kpi-catalog.md`.

## 0. Global rules
* 16:9 canvas 1280×720, one theme (neutral palette; one accent colour; categorical colours only for source/domain: Amazon, OBF, Generated — same colour on every page). Colour is never the only carrier (labels/patterns).
* **Footer on every page (page template, text from measure `ODbL Attribution`)**: "Contains data from Open Beauty Facts, available under the Open Database License." + link to ODbL 1.0.
* **Domain badge top-right on every page**: `Amazon (real, frozen Sep 2023)` / `OBF (real)` / `GENERATED DATA` / `Mixed`. Pages 4–6 additionally show a full-width banner "GENERATED DATA — synthetic (seed-based generator), not real customers, sales or stock". Page 3 brand panel with both domains shows both badges and the caveat "no real relationship between reviews and generated sales".
* No visual, tooltip, drill-through or export shows individual reviewers (no `reviewer_sk`, no review text, no customer e-mail/phone/birth year). Export of underlying data disabled for Viewers (tenant/report setting — DataOps).
* Sync slicers: Brand, Category (+ `source` fixed per page), Date (per page's own date role). Slicer panel left, collapsible. "Reset filters" bookmark button.
* Every KPI card has a tooltip page with: definition (KPI ID), grain, data origin, caveat.
* Alt text on all visuals; tab order top-left→bottom-right; ≥12 pt body.
* Default filters: pages 4–6 `order_status` in valid set (Q3).

## 1. Page "Overview"
Purpose: one-screen answer to "what do we have and how reliable is it?"
* Cards: Amazon Products (P01), OBF Products (P02), Brands (P03), Reviews (S01), Avg Rating (S02), Net Sales (C03, badged *generated*), Stockout Rate (I03, *generated*).
* Source-coverage panel: Brand Cross-Source Coverage (P05), Product Match Rate (P06) with text "product-level link is very low by design; brand is the pivot".
* Reliability strip: Hours Since Load per source (Q01) with red/amber/green and Test Pass Rate (Q05).
* Navigation buttons to pages 2–8.

## 2. Page "Catalogue — products, brands, categories"
* Slicers: Brand, Category, source.
* Matrix/bar: Top 20 brands by Amazon Products and OBF Products (side by side, two measures, sorted desc).
* Treemap: Products per category (source slicer fixed to one).
* Table: brand, Amazon products, OBF products, in both (✓), Avg Rating (min volume), Reviews.
* Bar: Attribute completeness (P08) per attribute.
* Drill-through target for brand (feeds pages 3–5).

## 3. Page "Reviews & satisfaction" (Amazon)
* Badge Amazon. Slicers: date (review role), Brand, Category, verified, min-review threshold (what-if).
* Cards: Reviews, Avg Rating, % Positive, % Negative, Satisfaction Index, % Verified.
* Column: Rating distribution (S06) 1–5.
* Line: Avg Rating and Reviews by month (dual axis, two charts stacked rather than dual axis) with YoY (S12) tooltip.
* Bar: Satisfaction Index by category; Top/Bottom 10 brands by Avg Rating (min volume applied).
* Scatter (product-level allowed, products are not personal): Reviews (x, log) vs Avg Rating (y), bubble = none; tooltip product title.
* Note text: "Data stops Sep 2023; last month incomplete."

## 4. Page "Consumer trends"
* Line: Reviews by month by top 5 categories (T01/T02); small multiples by category for Avg Rating (T04).
* Bar: Brand momentum (T03) — top 10 / bottom 10, min volume applied.
* OBF panel (badge OBF): label prevalence (T05) as bar by label; slicer category/brand; text "prevalence snapshot of the OBF database (EU-heavy), not a market trend".
* Optional line: OBF first-seen additions (T06) hidden until ≥6 months of history (conditional visibility via measure).

## 5. Page "Sales & commercial performance" (GENERATED)
* Banner. Slicers: date (order role), Country, Store, Channel, Loyalty tier, Brand, Category.
* Cards: Net Sales, Orders, AOV, Units per Order, Discount Rate, Active Customers, Repeat Customer Rate — each with MoM/YoY delta.
* Line: Net Sales by month with prior-year line.
* Bar: Net Sales by store country; map visual (country-level only, not address); Top 10 stores table.
* Matrix: Net Sales by Brand × Category with conditional bars.
* Pareto: Product Net Sales Rank vs cumulative share (C15).
* Bar: Net Sales by loyalty tier (C14); decomposition tree Net Sales → channel → country → store type.

## 6. Page "Stock & availability" (GENERATED)
* Banner. Slicers: date (stock role, single date default = last), Store, Country, Brand, Category.
* Cards: On Hand, On Order, Stockout Rate, Availability, Products Out of Stock.
* Line: Stockout Rate over time by country.
* Heat matrix: Brand/category × store country → Stockout Rate (conditional colour, diverging not required: sequential).
* Table: Top 20 product-store out of stock now with Stock Cover Days and 28-day sales; flag "indicative: stock and orders are generated independently".
* Bar: Overstock units (I07) by category with threshold parameter.

## 7. Page "Prices & promotions" (GENERATED; Amazon list price badge where used)
* Banner. Slicers: date, Brand, Category, Promotion type.
* Cards: Active Promotions, Promoted Product-Days, Promo Sales Share, Avg Discount on promoted lines, Price Changes.
* Line: Price history for a selected product (single-select slicer) — step line, with promotion windows as shaded bands (table below if bands unsupported).
* Bar: Promo Uplift by promotion type, with note "indicative; generator may not model uplift".
* Column: Realised Price Ratio by category.
* Panel (Amazon list price): distribution of Avg List Price by brand + Priced Item Coverage card ("81 % of Amazon items have no price").

## 8. Page "Data reliability & lineage"
* Table: per source — last load (Q01), SLO met (Q02), row-count drift (Q03), quarantine ratio (Q04), tests passed (Q05), with conditional icons.
* Line: Hours Since Load over last 30 days.
* Coverage block: Q06/P05/P06/Q08 as KPI cards with explanations.
* Sources & licences text box: Amazon Reviews 2023 (McAuley Lab; citation Hou et al., 2024; licence not stated — internal/demo use), Open Beauty Facts (ODbL 1.0 / DbCL 1.0; attribution above), generated data (seed, generator version from `dim_*._generator_version` if exposed). Known limits: Amazon frozen Sep 2023; match 0.26 %; generated data not correlated with reviews.
* Version card: dataset refresh time, model version.

## 9. Tooltip / drill-through pages
* `Tip – KPI`: definition / grain / origin / caveat (from a `kpi_dictionary` table loaded manually from `kpi-catalog.md`; optional).
* `Drill – Brand`: brand profile (both sources, rating, sales, stock) with badges for each domain.
* `Drill – Product` (Amazon item): list price, rating distribution, price history, stock; no reviewer content.

## 10. Accessibility, performance, QA checklist
* Max ~8 visuals/page; cross-filter off between unrelated domain visuals (edit interactions: review visuals do not filter sales).
* Contrast ≥4.5:1; keyboard navigation; titles state the metric and grain.
* QC checks before certification: each KPI card equals the reference SQL in `kpi-catalog.md` §10; ODbL footer on all pages; banner on pages 5–7; no PII field in Fields pane (search `reviewer`, `email`, `phone`, `birth`); RLS View-as (if enabled); refresh succeeds under `sa-powerbi`.
* Not verified: layout, rendering and performance — requires Power BI Desktop/Service.
