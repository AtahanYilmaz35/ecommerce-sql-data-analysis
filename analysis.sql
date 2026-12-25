-- Q01 | Sales and margin overview
-- Count delivered order headers once; report net merchandise sales after discounts and refunds.
SELECT
    COUNT(DISTINCT order_id) AS delivered_orders,
    COUNT(DISTINCT customer_id) AS buying_customers,
    SUM(sold_units) AS sold_units,
    SUM(returned_units) AS returned_units,
    ROUND(SUM(list_sales_cents) / 100.0, 2) AS list_sales_try,
    ROUND(SUM(discount_cents) / 100.0, 2) AS discounts_try,
    ROUND(SUM(booked_cents) / 100.0, 2) AS booked_sales_try,
    ROUND(SUM(refund_cents) / 100.0, 2) AS refunds_try,
    ROUND(SUM(net_sales_cents) / 100.0, 2) AS net_sales_try,
    ROUND(SUM(gross_profit_cents) / 100.0, 2) AS gross_profit_try,
    ROUND(100.0 * SUM(gross_profit_cents) / NULLIF(SUM(net_sales_cents), 0), 2) AS gross_margin_pct,
    ROUND(SUM(net_sales_cents) / 100.0 / NULLIF(COUNT(DISTINCT order_id), 0), 2) AS net_aov_try
FROM delivered_line_financials;

-- Q02 | Monthly revenue and month-over-month growth
-- Calendar spine preserves months with zero sales; first month's growth is undefined.
WITH months AS (
    SELECT DISTINCT month_key FROM calendar_days WHERE calendar_date BETWEEN '2025-01-01' AND '2025-12-31'
), monthly AS (
    SELECT month_key, SUM(net_sales_cents) AS net_cents, SUM(gross_profit_cents) AS profit_cents,
           COUNT(DISTINCT order_id) AS orders
    FROM delivered_line_financials
    GROUP BY month_key
), series AS (
    SELECT m.month_key, COALESCE(s.net_cents, 0) AS net_cents,
           COALESCE(s.profit_cents, 0) AS profit_cents, COALESCE(s.orders, 0) AS orders
    FROM months m LEFT JOIN monthly s ON s.month_key = m.month_key
), compared AS (
    SELECT *, LAG(net_cents) OVER (ORDER BY month_key) AS previous_cents FROM series
)
SELECT month_key, orders,
       ROUND(net_cents / 100.0, 2) AS net_sales_try,
       ROUND(profit_cents / 100.0, 2) AS gross_profit_try,
       ROUND(100.0 * (net_cents - previous_cents) / NULLIF(previous_cents, 0), 2) AS mom_growth_pct
FROM compared
ORDER BY month_key;

-- Q03 | Category contribution and profitability
WITH category_totals AS (
    SELECT category, SUM(retained_units) AS kept_units,
           SUM(net_sales_cents) AS revenue_cents, SUM(gross_profit_cents) AS profit_cents
    FROM delivered_line_financials GROUP BY category
)
SELECT category, kept_units,
       ROUND(revenue_cents / 100.0, 2) AS net_sales_try,
       ROUND(profit_cents / 100.0, 2) AS gross_profit_try,
       ROUND(100.0 * revenue_cents / NULLIF(SUM(revenue_cents) OVER (), 0), 2) AS revenue_share_pct,
       ROUND(100.0 * profit_cents / NULLIF(revenue_cents, 0), 2) AS margin_pct
FROM category_totals
ORDER BY revenue_cents DESC, category;

-- Q04 | Top three products by net revenue within each category
WITH product_totals AS (
    SELECT category, product_id, product_name, SUM(retained_units) AS kept_units,
           SUM(net_sales_cents) AS revenue_cents, SUM(gross_profit_cents) AS profit_cents
    FROM delivered_line_financials GROUP BY category, product_id, product_name
), ranked AS (
    SELECT *, DENSE_RANK() OVER (PARTITION BY category ORDER BY revenue_cents DESC) AS category_rank
    FROM product_totals
)
SELECT category, category_rank, product_name, kept_units,
       ROUND(revenue_cents / 100.0, 2) AS net_sales_try,
       ROUND(profit_cents / 100.0, 2) AS gross_profit_try
FROM ranked WHERE category_rank <= 3
ORDER BY category, category_rank, product_id;

-- Q05 | Repeat buyer rate by acquisition channel
-- Denominator: customers with at least one delivered order, not registered accounts.
WITH customer_orders AS (
    SELECT customer_id, COUNT(*) AS delivered_orders FROM orders
    WHERE status = 'Delivered' GROUP BY customer_id
)
SELECT c.acquisition_channel, COUNT(*) AS buying_customers,
       SUM(CASE WHEN o.delivered_orders >= 2 THEN 1 ELSE 0 END) AS repeat_buyers,
       ROUND(100.0 * SUM(CASE WHEN o.delivered_orders >= 2 THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0), 2) AS repeat_buyer_pct,
       ROUND(1.0 * SUM(o.delivered_orders) / NULLIF(COUNT(*), 0), 2) AS orders_per_buyer
FROM customer_orders o JOIN customers c ON c.customer_id = o.customer_id
GROUP BY c.acquisition_channel ORDER BY repeat_buyer_pct DESC, c.acquisition_channel;

-- Q06 | First-to-second delivered purchase within 30 days
-- Cohorts are based on first delivered order placed, with a complete 30-day window
-- before Dec 31. A second order on the same day counts if its order ID differs.
WITH ranked_orders AS (
    SELECT o.customer_id, o.order_id, o.order_date, d.month_key, d.day_index,
           ROW_NUMBER() OVER (PARTITION BY o.customer_id ORDER BY o.order_date, o.order_id) AS purchase_no
    FROM orders o JOIN calendar_days d ON d.calendar_date = o.order_date
    WHERE o.status = 'Delivered'
), first_second AS (
    SELECT f.customer_id, f.month_key,
           CASE WHEN s.day_index - f.day_index BETWEEN 0 AND 30 THEN 1 ELSE 0 END AS repeat_30d
    FROM ranked_orders f LEFT JOIN ranked_orders s ON s.customer_id = f.customer_id AND s.purchase_no = 2
    WHERE f.purchase_no = 1 AND f.order_date <= '2025-12-01'
)
SELECT month_key, COUNT(*) AS eligible_first_buyers,
       SUM(repeat_30d) AS repeated_within_30_days,
       ROUND(100.0 * SUM(repeat_30d) / NULLIF(COUNT(*), 0), 2) AS repeat_30d_pct
FROM first_second GROUP BY month_key ORDER BY month_key;

-- Q07 | Return exposure by category
-- Returns attributed to the original order date; rate uses units, not order lines.
SELECT category, SUM(sold_units) AS sold_units, SUM(returned_units) AS returned_units,
       ROUND(100.0 * SUM(returned_units) / NULLIF(SUM(sold_units), 0), 2) AS unit_return_pct,
       ROUND(SUM(refund_cents) / 100.0, 2) AS refunds_try,
       ROUND(100.0 * SUM(refund_cents) / NULLIF(SUM(booked_cents), 0), 2) AS refunded_sales_pct
FROM delivered_line_financials GROUP BY category
ORDER BY unit_return_pct DESC, category;

-- Q08 | Delivery service performance by carrier and customer region
-- Order-grain calculation avoids duplication when a basket has several products.
SELECT o.carrier, c.region, COUNT(*) AS delivered_orders,
       ROUND(AVG(1.0 * (actual.day_index - placed.day_index)), 2) AS avg_delivery_days,
       SUM(CASE WHEN actual.day_index > promised.day_index THEN 1 ELSE 0 END) AS late_orders,
       ROUND(100.0 * SUM(CASE WHEN actual.day_index > promised.day_index THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0), 2) AS late_pct
FROM orders o JOIN customers c ON c.customer_id = o.customer_id
JOIN calendar_days actual ON actual.calendar_date = o.delivered_date
JOIN calendar_days promised ON promised.calendar_date = o.promised_date
JOIN calendar_days placed ON placed.calendar_date = o.order_date
WHERE o.status = 'Delivered'
GROUP BY o.carrier, c.region ORDER BY o.carrier, late_pct DESC, c.region;

-- Q09 | Cancellation rate by sales channel
SELECT channel, COUNT(*) AS placed_orders,
       SUM(CASE WHEN status = 'Cancelled' THEN 1 ELSE 0 END) AS cancelled_orders,
       ROUND(100.0 * SUM(CASE WHEN status = 'Cancelled' THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0), 2) AS cancellation_pct
FROM orders GROUP BY channel ORDER BY cancellation_pct DESC, channel;

-- Q10 | Frequently co-purchased categories
-- Deduplicate category presence within an order before self-joining.
WITH order_categories AS (
    SELECT DISTINCT order_id, category FROM delivered_line_financials
), pair_counts AS (
    SELECT a.category AS category_a, b.category AS category_b, COUNT(*) AS joint_orders
    FROM order_categories a JOIN order_categories b ON a.order_id = b.order_id AND a.category < b.category
    GROUP BY a.category, b.category
), total_orders AS (
    SELECT COUNT(*) AS delivered_orders FROM orders WHERE status = 'Delivered'
)
SELECT p.category_a, p.category_b, p.joint_orders,
       ROUND(100.0 * p.joint_orders / NULLIF(t.delivered_orders, 0), 2) AS support_pct
FROM pair_counts p CROSS JOIN total_orders t
ORDER BY p.joint_orders DESC, p.category_a, p.category_b;

-- Q11 | Net revenue concentration by buyer decile
-- NTILE groups nearly equal buyer counts. ID breaks revenue ties deterministically.
WITH buyer_sales AS (
    SELECT customer_id, SUM(net_sales_cents) AS revenue_cents
    FROM delivered_line_financials GROUP BY customer_id
), ranked AS (
    SELECT *, NTILE(10) OVER (ORDER BY revenue_cents DESC, customer_id) AS revenue_decile
    FROM buyer_sales
), deciles AS (
    SELECT revenue_decile, COUNT(*) AS buyers, SUM(revenue_cents) AS revenue_cents
    FROM ranked GROUP BY revenue_decile
)
SELECT revenue_decile, buyers, ROUND(revenue_cents / 100.0, 2) AS net_sales_try,
       ROUND(100.0 * revenue_cents / NULLIF(SUM(revenue_cents) OVER (), 0), 2) AS revenue_share_pct,
       ROUND(100.0 * SUM(revenue_cents) OVER (ORDER BY revenue_decile ROWS UNBOUNDED PRECEDING)
             / NULLIF(SUM(revenue_cents) OVER (), 0), 2) AS cumulative_share_pct
FROM deciles ORDER BY revenue_decile;

-- Q12 | Refund reasons and refunded units
SELECT r.reason, COUNT(*) AS return_events, SUM(r.returned_quantity) AS returned_units,
       ROUND(SUM(CAST(r.returned_quantity AS BIGINT) * (i.unit_price_cents - i.unit_discount_cents)) / 100.0, 2) AS refunds_try
FROM item_returns r JOIN order_items i ON i.order_item_id = r.order_item_id
JOIN orders o ON o.order_id = i.order_id
WHERE o.status = 'Delivered'
GROUP BY r.reason ORDER BY returned_units DESC, r.reason;

-- Q13 | New and returning purchases by order month
-- First order is the first observed delivered order in this dataset, not lifetime first.
WITH purchase_number AS (
    SELECT o.order_id, d.month_key,
           ROW_NUMBER() OVER (PARTITION BY o.customer_id ORDER BY o.order_date, o.order_id) AS purchase_no
    FROM orders o JOIN calendar_days d ON d.calendar_date = o.order_date
    WHERE o.status = 'Delivered'
)
SELECT month_key, COUNT(*) AS delivered_orders,
       SUM(CASE WHEN purchase_no = 1 THEN 1 ELSE 0 END) AS first_purchases,
       SUM(CASE WHEN purchase_no > 1 THEN 1 ELSE 0 END) AS repeat_purchases,
       ROUND(100.0 * SUM(CASE WHEN purchase_no > 1 THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0), 2) AS repeat_purchase_pct
FROM purchase_number GROUP BY month_key ORDER BY month_key;
