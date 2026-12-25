# E-commerce Sales, Retention & Returns Analysis

An end-to-end SQL analysis of a fictional online retailer operating in Türkiye. The project uses a normalized relational database to answer questions about merchandise profitability, repeat purchasing, returns, fulfilment, and customer concentration. It covers orders placed in 2025, with returns observed through 15 February 2026.

![Monthly net sales and category return rates calculated from the SQL dataset](analysis-preview.png)

## What the data shows

| Metric | Value |
|---|---:|
| Placed orders | 4,200 |
| Delivered orders | 3,973 |
| Buying customers | 591 |
| Net merchandise revenue | ₺3,318,949.25 |
| Refunds | ₺239,788.25 |
| Gross merchandise profit | ₺1,382,468.25 |
| Gross merchandise margin | 41.65% |

Three examples of how the analysis could inform a retailer's decisions:

- **Category economics (Q03, Q07).** Accessories contributes 30.34% of net revenue but has a 9.22% unit return rate, the highest of the five categories. Investigating returns at SKU level would be more useful than increasing category sales indiscriminately. Lifestyle has a lower revenue share (11.44%) but a higher gross margin (51.12%).
- **Seasonality (Q02).** November net sales reach ₺385,173.75, 51.56% above October. Comparing stock availability, discounts and fulfilment capacity would be a sensible next step. The simulated demand and promotional rules deliberately make November stronger; the result is not independent evidence of real seasonality.
- **Buyer concentration (Q11).** The top buyer decile, 60 customers, accounts for 33.85% of net revenue. A retailer might track the retention of high-value buyers, while considering acquisition and retention costs before offering incentives.

All values are computed from the supplied synthetic data. [Full results for all 13 business questions, including data-quality checks.](results.md)

## Database design

The database has six tables, primary and foreign keys, unique line-level product keys and check constraints. Monetary amounts are stored as integer minor units (kuruş), avoiding binary floating-point arithmetic in the underlying financial calculations.

```mermaid
erDiagram
    CALENDAR_DAYS ||--o{ CUSTOMERS : registration_date
    CALENDAR_DAYS ||--o{ ORDERS : order_date
    CUSTOMERS ||--o{ ORDERS : places
    ORDERS ||--|{ ORDER_ITEMS : contains
    PRODUCTS ||--o{ ORDER_ITEMS : identifies
    ORDER_ITEMS ||--o| ITEM_RETURNS : may_have
    CALENDAR_DAYS ||--o{ ITEM_RETURNS : returned_date
```

| Table | Grain | Rows |
|---|---|---:|
| `calendar_days` | One calendar date; also referenced by promised and delivered dates | 595 |
| `customers` | One registered customer ID, channel and region | 700 |
| `products` | One SKU with reference price and cost | 30 |
| `orders` | One order, status, delivery promise and actual delivery | 4,200 |
| `order_items` | One product per order, with historical quantity, price, discount and cost | 7,187 |
| `item_returns` | At most one return record per original item; partial quantities allowed | 463 |

The `delivered_line_financials` view defines the financial calculation at line level. Cancelled orders are excluded from delivered financial metrics. Returns are linked by `order_item_id`, so a multi-product order does not multiply revenue or refunds. Order counts use distinct order IDs or the order header table.

## Analysis questions

| Query | Question | SQL technique |
|---|---|---|
| Q01 | What are the core sales and margin KPIs? | Aggregation, distinct count, null-safe division |
| Q02 | How do monthly sales and growth change? | Calendar spine, CTE, `LAG` |
| Q03 | Which categories generate revenue and margin? | Grouping, window share |
| Q04 | Which products lead within each category? | `DENSE_RANK`, partitioning |
| Q05 | Which acquisition channels have repeat buyers? | Conditional aggregation, customer-level grouping |
| Q06 | Do new buyers return within 30 days? | `ROW_NUMBER`, self-join, cohort eligibility |
| Q07 | Which categories have elevated return rates? | Unit-based rates, financial exposure |
| Q08 | Where are deliveries late? | Date-dimension joins, order-grain aggregation |
| Q09 | How often are orders cancelled by channel? | Conditional counting |
| Q10 | Which categories are purchased together? | Distinct category baskets, self-join |
| Q11 | How concentrated is revenue among buyers? | `NTILE`, cumulative window sum |
| Q12 | Which reasons drive refunds? | Multi-table join, conditional scope |
| Q13 | How does the mix of new and repeat orders change? | Customer purchase sequencing |

SQL source: [`analysis.sql`](analysis.sql). Data checks: [`quality_checks.sql`](quality_checks.sql).

## Run the project

**Option 1: SQLite, verified.** `ecommerce.sqlite` is ready to open in a SQLite database viewer. Alternatively, the Python standard-library runner builds a fresh database in memory, runs all questions and independently validates their results. No packages are required.

```bash
python run_analysis.py
python run_analysis.py --write-results
```

Regenerate the source data deterministically with `python generate_data.py`. To create another SQLite database file, rename or remove an existing `ecommerce.sqlite` first and run `python run_analysis.py --export-db`.

**Option 2: SQL Server / SSMS.** The SQL files avoid SQLite-specific analytical functions and are written using common SQL syntax. Create a new empty database, select it in SSMS, and execute `schema.sql`, `seed.sql`, `views.sql` (in a separate query batch), `analysis.sql`, and `quality_checks.sql` in that order. SQL Server was not available for runtime testing; SQLite is the verified engine.

## Metric and data limitations

- Net sales = selling price × sold units − discounts − refunds. Refunds are calculated at the original discounted selling price and attributed to the original order month rather than the refund cash-flow month.
- Gross merchandise profit = net sales − cost of retained units. Returned items are assumed to be restockable. Freight, VAT, labour, return-processing fees, marketing and other overheads are excluded; this is not net profit.
- Average order value divides net sales by delivered orders, including fully refunded delivered orders. The order count is not the number of order lines.
- The 30-day repeat-purchase cohort excludes first orders after 1 December 2025 because their full observation window extends beyond the sales period. A small eligible December cohort can be noisy. First purchases are first observed orders, not known lifetime history.
- Acquisition, return probabilities, delivery delays and promotions are simulated. The results illustrate methods, not evidence about a real retailer or causal effects.

## Reproducibility and validation

`generate_data.py` creates `seed.sql` from a fixed seed. `run_analysis.py` checks database integrity, runs 11 SQL data checks and compares all 13 result sets with independent Python calculations. `results.md` contains the actual query outputs. The optional `make_chart.py` uses matplotlib to regenerate the chart from the same SQL results.

This portfolio learning project was developed with AI assistance. The implementation and dataset are synthetic and do not represent employment experience or proprietary business information.
