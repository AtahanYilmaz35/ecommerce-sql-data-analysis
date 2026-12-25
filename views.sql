-- One row per delivered order line. Returns link to the original line, not the
-- order header. Amounts remain integer minor units until presentation.
CREATE VIEW delivered_line_financials AS
SELECT
    o.order_id,
    o.customer_id,
    o.order_date,
    d.month_key,
    o.channel,
    c.region,
    i.order_item_id,
    i.product_id,
    p.product_name,
    p.category,
    i.quantity AS sold_units,
    COALESCE(r.returned_quantity, 0) AS returned_units,
    i.quantity - COALESCE(r.returned_quantity, 0) AS retained_units,
    CAST(i.quantity AS BIGINT) * i.unit_price_cents AS list_sales_cents,
    CAST(i.quantity AS BIGINT) * i.unit_discount_cents AS discount_cents,
    CAST(i.quantity AS BIGINT) * (i.unit_price_cents - i.unit_discount_cents) AS booked_cents,
    CAST(COALESCE(r.returned_quantity, 0) AS BIGINT) * (i.unit_price_cents - i.unit_discount_cents) AS refund_cents,
    CAST(i.quantity - COALESCE(r.returned_quantity, 0) AS BIGINT) * (i.unit_price_cents - i.unit_discount_cents) AS net_sales_cents,
    CAST(i.quantity - COALESCE(r.returned_quantity, 0) AS BIGINT) * i.unit_cost_cents AS retained_cost_cents,
    CAST(i.quantity - COALESCE(r.returned_quantity, 0) AS BIGINT) * (i.unit_price_cents - i.unit_discount_cents - i.unit_cost_cents) AS gross_profit_cents
FROM order_items i
JOIN orders o ON o.order_id = i.order_id
JOIN customers c ON c.customer_id = o.customer_id
JOIN products p ON p.product_id = i.product_id
JOIN calendar_days d ON d.calendar_date = o.order_date
LEFT JOIN item_returns r ON r.order_item_id = i.order_item_id
WHERE o.status = 'Delivered';
