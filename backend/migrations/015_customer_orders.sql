-- Customer self-service ordering, placed from the client mobile app.
--
-- Shape of the feature:
--   * A customer registers themselves in the app (phone = login identity)
--     and tells us where they are: region, district, town/street, plus a
--     free-text landmark so a driver can actually find the shop.
--   * They browse products, build an order, and submit it.
--   * Staff see the order in the core system and schedule delivery: a
--     delivery date plus exactly which items and quantities go out that
--     day. An order can be split across several delivery days.
--
-- Deliberately NOT wired into the sales/stock ledger: confirming a
-- delivery here records an intention, not a movement. Staff still record
-- the actual sale the normal way when goods leave. Keeping the order
-- flow out of the ledger means a customer-facing feature can never
-- corrupt stock or revenue figures.

-- ─────────────────────────────────────────────────────────────────────
-- 1. Geography
-- ─────────────────────────────────────────────────────────────────────
-- Dropdown source for registration. Free text was the alternative, but
-- "Dar", "Dar es Salaam" and "DSM" being three different places makes
-- grouping deliveries by area impossible.
CREATE TABLE IF NOT EXISTS region (
  id SERIAL PRIMARY KEY,
  name VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS district (
  id SERIAL PRIMARY KEY,
  region_id INTEGER NOT NULL REFERENCES region(id) ON DELETE CASCADE,
  name VARCHAR(100) NOT NULL,
  UNIQUE (region_id, name)
);

CREATE INDEX IF NOT EXISTS idx_district_region ON district(region_id);

-- ─────────────────────────────────────────────────────────────────────
-- 2. Customer accounts
-- ─────────────────────────────────────────────────────────────────────
-- App accounts extend the EXISTING customer table rather than living in
-- their own: a self-registered customer must be the same entity staff
-- already attribute sales and debts to, otherwise the same shop ends up
-- as two unrelated records.
ALTER TABLE customer ADD COLUMN IF NOT EXISTS password TEXT;
ALTER TABLE customer ADD COLUMN IF NOT EXISTS region_id INTEGER REFERENCES region(id) ON DELETE SET NULL;
ALTER TABLE customer ADD COLUMN IF NOT EXISTS district_id INTEGER REFERENCES district(id) ON DELETE SET NULL;
ALTER TABLE customer ADD COLUMN IF NOT EXISTS town VARCHAR(150);
ALTER TABLE customer ADD COLUMN IF NOT EXISTS landmark TEXT;
ALTER TABLE customer ADD COLUMN IF NOT EXISTS registered_via_app BOOLEAN NOT NULL DEFAULT false;

-- Phone is the login identity, but only for accounts that can actually
-- log in. Staff-created customers routinely share a blank/duplicate
-- phone, so a plain UNIQUE would break existing data — hence partial.
CREATE UNIQUE INDEX IF NOT EXISTS uniq_customer_app_phone
  ON customer (phone) WHERE password IS NOT NULL;

-- ─────────────────────────────────────────────────────────────────────
-- 3. Orders
-- ─────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS customer_order (
  id SERIAL PRIMARY KEY,
  customer_id INTEGER NOT NULL REFERENCES customer(id) ON DELETE RESTRICT,
  order_date DATE NOT NULL DEFAULT CURRENT_DATE,
  status TEXT NOT NULL DEFAULT 'PENDING',
  notes TEXT,
  cancelled_at TIMESTAMP WITHOUT TIME ZONE,
  cancelled_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL,
  -- Status is DERIVED from the deliveries below, never set by hand
  -- (except CANCELLED). See recomputeOrderStatus in routes/orders.js:
  --   nothing scheduled          -> PENDING
  --   some lines scheduled       -> PARTIALLY_SCHEDULED
  --   every line fully scheduled -> SCHEDULED
  --   some scheduled days done   -> PARTIALLY_DELIVERED
  --   everything delivered       -> DELIVERED
  CONSTRAINT customer_order_status_check CHECK (
    status IN ('PENDING', 'PARTIALLY_SCHEDULED', 'SCHEDULED',
               'PARTIALLY_DELIVERED', 'DELIVERED', 'CANCELLED')
  )
);

CREATE INDEX IF NOT EXISTS idx_customer_order_customer ON customer_order(customer_id);
CREATE INDEX IF NOT EXISTS idx_customer_order_status ON customer_order(status);
CREATE INDEX IF NOT EXISTS idx_customer_order_date ON customer_order(order_date);

-- unit_price is snapshotted at order time: the customer was quoted a
-- total in the app, and a later price change must not silently rewrite
-- what they agreed to.
CREATE TABLE IF NOT EXISTS customer_order_item (
  id SERIAL PRIMARY KEY,
  order_id INTEGER NOT NULL REFERENCES customer_order(id) ON DELETE CASCADE,
  product_id INTEGER NOT NULL REFERENCES product(id) ON DELETE RESTRICT,
  quantity NUMERIC(14,3) NOT NULL CHECK (quantity > 0),
  unit_price NUMERIC(14,2) NOT NULL CHECK (unit_price >= 0),
  UNIQUE (order_id, product_id)
);

CREATE INDEX IF NOT EXISTS idx_customer_order_item_order ON customer_order_item(order_id);

-- ─────────────────────────────────────────────────────────────────────
-- 4. Scheduled deliveries
-- ─────────────────────────────────────────────────────────────────────
-- One row per promised delivery day. An order with 100 loaves can be
-- split into 40 on Monday and 60 on Thursday, so this is one-to-many.
CREATE TABLE IF NOT EXISTS customer_order_delivery (
  id SERIAL PRIMARY KEY,
  order_id INTEGER NOT NULL REFERENCES customer_order(id) ON DELETE CASCADE,
  delivery_date DATE NOT NULL,
  notes TEXT,
  -- Set when the goods actually went out, which is what separates "we
  -- promised Thursday" from "Thursday happened". Left NULL until staff
  -- confirm it, so a promised date passing does not by itself claim the
  -- customer was served.
  delivered_at TIMESTAMP WITHOUT TIME ZONE,
  delivered_by INTEGER,
  created_by INTEGER,
  created_at TIMESTAMP WITHOUT TIME ZONE DEFAULT NOW() NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_customer_order_delivery_order ON customer_order_delivery(order_id);
CREATE INDEX IF NOT EXISTS idx_customer_order_delivery_date ON customer_order_delivery(delivery_date);

CREATE TABLE IF NOT EXISTS customer_order_delivery_item (
  id SERIAL PRIMARY KEY,
  delivery_id INTEGER NOT NULL REFERENCES customer_order_delivery(id) ON DELETE CASCADE,
  order_item_id INTEGER NOT NULL REFERENCES customer_order_item(id) ON DELETE CASCADE,
  quantity NUMERIC(14,3) NOT NULL CHECK (quantity > 0),
  UNIQUE (delivery_id, order_item_id)
);

CREATE INDEX IF NOT EXISTS idx_customer_order_delivery_item_delivery
  ON customer_order_delivery_item(delivery_id);
CREATE INDEX IF NOT EXISTS idx_customer_order_delivery_item_order_item
  ON customer_order_delivery_item(order_item_id);

-- ─────────────────────────────────────────────────────────────────────
-- 5. Over-delivery guard
-- ─────────────────────────────────────────────────────────────────────
-- Nothing may promise a customer more of a product than they ordered.
-- Enforced in the database rather than only in the route, because two
-- staff scheduling deliveries for the same order at the same time would
-- each pass an application-level check against a stale total.
CREATE OR REPLACE FUNCTION assert_delivery_within_order()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  ordered NUMERIC(14,3);
  scheduled NUMERIC(14,3);
  pname TEXT;
BEGIN
  SELECT oi.quantity, p.name INTO ordered, pname
  FROM customer_order_item oi
  JOIN product p ON p.id = oi.product_id
  WHERE oi.id = NEW.order_item_id;

  -- Order line deleted in this same transaction: nothing to enforce.
  IF ordered IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT COALESCE(SUM(quantity), 0) INTO scheduled
  FROM customer_order_delivery_item
  WHERE order_item_id = NEW.order_item_id;

  IF scheduled > ordered THEN
    RAISE EXCEPTION
      'Scheduled deliveries for % total % but only % were ordered',
      pname, scheduled, ordered;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_delivery_within_order ON customer_order_delivery_item;
CREATE CONSTRAINT TRIGGER trg_delivery_within_order
  AFTER INSERT OR UPDATE ON customer_order_delivery_item
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION assert_delivery_within_order();

-- ─────────────────────────────────────────────────────────────────────
-- 6. Permissions
-- ─────────────────────────────────────────────────────────────────────
INSERT INTO tasks (code, display, category) VALUES
  ('can_see_orders', 'Can see customer orders', 'Orders'),
  ('can_schedule_order_delivery', 'Can schedule order delivery', 'Orders'),
  ('can_cancel_order', 'Can cancel customer order', 'Orders')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_tasks (role_id, task_id)
SELECT r.id, t.id
FROM roles r
CROSS JOIN tasks t
WHERE r.name = 'admin'
  AND t.code IN ('can_see_orders', 'can_schedule_order_delivery', 'can_cancel_order')
ON CONFLICT DO NOTHING;
