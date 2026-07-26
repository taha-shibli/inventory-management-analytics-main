# Inventory Management Analytics: ABC-XYZ Segmentation & Stock Risk Optimization

An end-to-end analytics project that turns 17 months of raw order data into a stock policy a warehouse manager could actually act on — built with Excel/Power Query, MySQL, and Power BI.

## Overview

A single-warehouse distribution business stocks 303 SKUs, all weight-based (Kg). Reordering is currently reactive: there's no systematic way to know which items deserve tight control, which can be left alone, or what stock level should trigger a reorder. This causes two opposite failures at once — stockouts on items that matter, and cash tied up in stock that doesn't move.

This project builds a data-driven system that answers, per SKU: how important is this item, how predictable is its demand, what should its safety stock and reorder point be, and is it currently healthy or at risk.

## The Data

Two source tables:

- **Past Orders** — 33,919 transactions, Jan 2019–Jun 2020 (~17 months)
- **Stock** — master list of all 303 SKUs, with current stock, average/max supplier lead time, and unit price

Before any analysis, I opened the raw file and found two things worth fixing rather than ignoring:

- **~3,720 rows (11% of all orders)** had `Order Date` stored as a raw Excel serial number instead of a date — a silent bug that would have broken every downstream aggregation if left uncaught.
- **13 SKUs** exist in the Stock master list but were never ordered once in 17 months — dead stock sitting in the warehouse with zero sales history.

## Approach

The project splits work by tool, using each one for what it's actually good at:

- **Excel / Power Query** — clean the raw data: fix the serial-date bug, correct data types, standardize column names, and shape two flat tables ready for a database.
- **MySQL** — do the analytical heavy lifting: weekly demand aggregation, ABC/XYZ classification, safety stock and reorder point calculation, using SQL window functions instead of iterative logic.
- **Power BI** — visualize the output only. The dashboards connect directly to SQL views and use a handful of simple DAX measures, nothing more.

The SQL logic was built twice, deliberately. `02_inventory_analysis_final.sql` is the original CTE chain — one long query used to work out the logic step by step. Once the logic was correct, it was refactored into `create_inventory_views.sql`, a set of reusable SQL views that Power BI connects to directly. This mirrors how the equivalent tutorial project handled this same logic inside Power BI, using nested DAX and a 303 × 78-week cross join (~23,600 rows generated and iterated row-by-row). Window functions in SQL do the same job in a single pass — which is the main technical decision this project is built around.

The classification and revenue metrics use a trailing 12-month window (13 Jun 2019 – 13 Jun 2020) rather than the full 17-month raw range, so that every SKU is compared on the same annual footing regardless of when it was first ordered.

## Questions This Project Answers

**Foundation**
1. Which SKUs generate most of the revenue? (ABC classification, cumulative revenue %)
2. Which SKUs have stable vs. volatile weekly demand? (XYZ classification, coefficient of variation)
3. What happens when you cross ABC × XYZ into a 9-cell risk matrix?
4. What should safety stock and reorder point be per SKU, given its demand variability and lead time?
5. Which SKUs are out of stock, below safety stock, or fine right now?
6. How fast is inventory turning over, and where is it slow?

**Beyond the basics**
7. What % of total revenue is currently sitting in at-risk SKUs — not just how many SKUs are affected?
8. Where is capital being wasted, in dead stock and in overstock?
9. Does a longer supplier lead time actually predict stockout risk?
10. What does each ABC-XYZ segment mean in practice — turned into an actual reorder policy, not just a table?

## Key Findings

- **Revenue is heavily concentrated.** 34 SKUs (12% of the active portfolio) are classified as high-value (Category A) and generate **$292M — roughly 70%** of the $420.18M in annual revenue. At the other end, 205 low-value SKUs (71% of the portfolio) contribute only about 10%.
- **$247.51M of annual revenue currently sits in at-risk SKUs** — items that are out of stock or below their safety stock threshold. Weighting risk by revenue rather than raw SKU count changes the priority list significantly: a stockout on a low-value item and a stockout on a high-value item are not equally urgent.
- **$36.79M in capital is tied up in overstock** — 70 SKUs sitting on more than 6 months of stock cover.
- **$41.25K in dead stock capital** across the 13 SKUs with zero sales in 17 months. Small relative to the other figures, but a genuine, fully recoverable number, concentrated in just two SKUs (2884AA and 2895CA account for $34.8K of it).
- **Lead time predicts risk.** SKUs currently below safety stock or out of stock average 57–60 days of lead time, versus 39.5 days for healthy SKUs — a real gap, not a marginal one. This points to a supplier-negotiation conversation for the slowest-moving suppliers, not just a stock-level fix.
- **Inventory turnover varies up to 15x by segment** — from 1.6 times a year (low-value, unpredictable demand) to over 25 times a year (high-value, stable demand). A single blanket reorder policy would have badly under-served the fast movers and over-stocked the slow ones.

## Dashboards

Three Power BI pages, each answering a different question:

1. **Inventory Health Command Center** — executive view of what's broken right now: revenue at risk, dead stock, overstock, and which specific SKUs are driving each number.
2. **Demand Segmentation & Strategic Policy** — the ABC × XYZ matrix, translated into a concrete reorder policy per segment, plus lead time patterns across segments.
3. **Warehouse Asset Valuation & Stock Profile** — capital distribution, stock health breakdown, turnover ratio by segment, and weekly revenue trend.

*(Screenshots/exports of all three pages are included in this repo.)*

## Repository Structure

```
├── README.md
├── 01_schema_setup.sql              # Table creation, keys, date-cleanup steps
├── 02_inventory_analysis_final.sql  # Original CTE chain — analysis logic, worked out step by step
├── create_inventory_views.sql       # Final version: same logic refactored into reusable SQL views
├── clean_past_orders.csv            # Cleaned fact table (post Power Query)
├── clean_stock.csv                  # Cleaned dimension table (post Power Query)
├── calendar.csv                     # Supporting date table
├── processed-inventory-data.xlsx    # Power Query output
└── dashboards/                      # Power BI dashboard exports
```

## Notes & Limitations

- The analysis assumes a single warehouse and a fixed 95%-service-level safety stock formula (Z = 1.65); a multi-warehouse or variable-service-level setup would need a different model.
- Weekly demand is used as the base unit for variability (coefficient of variation) rather than daily, which smooths out day-to-day noise but may understate short-term volatility for a handful of low-volume SKUs.
- The 12-month analysis window was a deliberate choice for consistency, not a limitation of the data — the full 17 months are available in the raw files if a longer trend view is needed.
