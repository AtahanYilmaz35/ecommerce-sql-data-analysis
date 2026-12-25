-- Create in a new, empty database. Common SQL syntax; tested in SQLite.
CREATE TABLE calendar_days (
    calendar_date DATE NOT NULL PRIMARY KEY,
    month_key VARCHAR(7) NOT NULL,
    day_index INT NOT NULL UNIQUE,
    month_index INT NOT NULL
);

CREATE TABLE customers (
    customer_id INT NOT NULL PRIMARY KEY,
    registered_date DATE NOT NULL REFERENCES calendar_days(calendar_date),
    acquisition_channel VARCHAR(20) NOT NULL
        CHECK (acquisition_channel IN ('Organic', 'Paid search', 'Social', 'Referral')),
    region VARCHAR(20) NOT NULL
);

CREATE TABLE products (
    product_id INT NOT NULL PRIMARY KEY,
    sku VARCHAR(20) NOT NULL UNIQUE,
    product_name VARCHAR(80) NOT NULL,
    category VARCHAR(30) NOT NULL,
    list_price_cents INT NOT NULL CHECK (list_price_cents > 0),
    standard_cost_cents INT NOT NULL CHECK (standard_cost_cents >= 0),
    CHECK (standard_cost_cents <= list_price_cents)
);

CREATE TABLE orders (
    order_id INT NOT NULL PRIMARY KEY,
    customer_id INT NOT NULL REFERENCES customers(customer_id),
    order_date DATE NOT NULL REFERENCES calendar_days(calendar_date),
    status VARCHAR(12) NOT NULL CHECK (status IN ('Delivered', 'Cancelled')),
    channel VARCHAR(12) NOT NULL CHECK (channel IN ('Web', 'Mobile')),
    carrier VARCHAR(20) NOT NULL,
    promised_date DATE NOT NULL REFERENCES calendar_days(calendar_date),
    delivered_date DATE NULL REFERENCES calendar_days(calendar_date),
    CHECK (promised_date >= order_date),
    CHECK ((status = 'Delivered' AND delivered_date IS NOT NULL AND delivered_date >= order_date)
        OR (status = 'Cancelled' AND delivered_date IS NULL))
);

CREATE TABLE order_items (
    order_item_id INT NOT NULL PRIMARY KEY,
    order_id INT NOT NULL REFERENCES orders(order_id),
    product_id INT NOT NULL REFERENCES products(product_id),
    quantity INT NOT NULL CHECK (quantity > 0),
    unit_price_cents INT NOT NULL CHECK (unit_price_cents > 0),
    unit_discount_cents INT NOT NULL CHECK (unit_discount_cents >= 0),
    unit_cost_cents INT NOT NULL CHECK (unit_cost_cents >= 0),
    CHECK (unit_discount_cents < unit_price_cents),
    UNIQUE (order_id, product_id)
);

CREATE TABLE item_returns (
    return_id INT NOT NULL PRIMARY KEY,
    order_item_id INT NOT NULL UNIQUE REFERENCES order_items(order_item_id),
    returned_date DATE NOT NULL REFERENCES calendar_days(calendar_date),
    returned_quantity INT NOT NULL CHECK (returned_quantity > 0),
    reason VARCHAR(30) NOT NULL CHECK (reason IN ('Changed mind', 'Damaged', 'Not as described', 'Wrong item'))
);

CREATE INDEX ix_orders_customer_date ON orders(customer_id, order_date);
CREATE INDEX ix_orders_status_date ON orders(status, order_date);
CREATE INDEX ix_order_items_product ON order_items(product_id);
