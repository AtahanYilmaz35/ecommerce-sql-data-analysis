-- Every check returns a count of invalid records. Expected value: zero.
SELECT 'order_before_registration' AS check_name, COUNT(*) AS invalid_rows
FROM orders o JOIN customers c ON c.customer_id = o.customer_id WHERE o.order_date < c.registered_date
UNION ALL
SELECT 'order_without_items', COUNT(*) FROM orders o WHERE NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id)
UNION ALL
SELECT 'order_outside_sales_year', COUNT(*) FROM orders WHERE order_date < '2025-01-01' OR order_date > '2025-12-31'
UNION ALL
SELECT 'return_on_cancelled_order', COUNT(*) FROM item_returns r JOIN order_items i ON i.order_item_id = r.order_item_id JOIN orders o ON o.order_id = i.order_id WHERE o.status <> 'Delivered'
UNION ALL
SELECT 'returned_quantity_exceeds_quantity', COUNT(*) FROM item_returns r JOIN order_items i ON i.order_item_id = r.order_item_id WHERE r.returned_quantity > i.quantity
UNION ALL
SELECT 'return_before_delivery', COUNT(*) FROM item_returns r JOIN order_items i ON i.order_item_id = r.order_item_id JOIN orders o ON o.order_id = i.order_id WHERE r.returned_date < o.delivered_date
UNION ALL
SELECT 'return_after_snapshot', COUNT(*) FROM item_returns WHERE returned_date > '2026-02-15'
UNION ALL
SELECT 'negative_net_sales', COUNT(*) FROM delivered_line_financials WHERE net_sales_cents < 0
UNION ALL
SELECT 'line_revenue_reconciliation', COUNT(*) FROM delivered_line_financials WHERE booked_cents - refund_cents <> net_sales_cents OR list_sales_cents - discount_cents <> booked_cents
UNION ALL
SELECT 'line_quantity_reconciliation', COUNT(*) FROM delivered_line_financials WHERE sold_units - returned_units <> retained_units
UNION ALL
SELECT 'line_profit_reconciliation', COUNT(*) FROM delivered_line_financials WHERE net_sales_cents - retained_cost_cents <> gross_profit_cents;
