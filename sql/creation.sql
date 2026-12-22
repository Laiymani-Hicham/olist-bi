-- OLIST BI - CREATION SCRIPT
-- Creates the src, staging and dw layers. Run first, on a new database.
-- Target grain: one row per order item (order_id, order_item_id).
-- WARNING: drops and recreates the src tables and the whole dw schema, model scores included.
BEGIN;

CREATE SCHEMA IF NOT EXISTS src;
CREATE SCHEMA IF NOT EXISTS staging;

-- Raw layer: exact copy of the CSV files, every column as text.
DROP TABLE IF EXISTS src.orders;
CREATE TABLE src.orders (
  order_id text,
  customer_id text,
  order_status text,
  order_purchase_timestamp text,
  order_approved_at text,
  order_delivered_carrier_date text,
  order_delivered_customer_date text,
  order_estimated_delivery_date text
);
DROP TABLE IF EXISTS src.order_items;
CREATE TABLE src.order_items (
  order_id text,
  order_item_id text,
  product_id text,
  seller_id text,
  shipping_limit_date text,
  price text,
  freight_value text
);
DROP TABLE IF EXISTS src.order_payments;
CREATE TABLE src.order_payments (
  order_id text,
  payment_sequential text,
  payment_type text,
  payment_installments text,
  payment_value text
);
DROP TABLE IF EXISTS src.order_reviews;
CREATE TABLE src.order_reviews (
  review_id text,
  order_id text,
  review_score text,
  review_comment_title text,
  review_comment_message text,
  review_creation_date text,
  review_answer_timestamp text
);
DROP TABLE IF EXISTS src.customers;
CREATE TABLE src.customers (
  customer_id text,
  customer_unique_id text,
  customer_zip_code_prefix text,
  customer_city text,
  customer_state text
);
DROP TABLE IF EXISTS src.sellers;
CREATE TABLE src.sellers (
  seller_id text,
  seller_zip_code_prefix text,
  seller_city text,
  seller_state text
);
DROP TABLE IF EXISTS src.products;
CREATE TABLE src.products (
  product_id text,
  product_category_name text,
  product_name_lenght text,
  product_description_lenght text,
  product_photos_qty text,
  product_weight_g text,
  product_length_cm text,
  product_height_cm text,
  product_width_cm text
);
DROP TABLE IF EXISTS src.category_translation;
CREATE TABLE src.category_translation (
  product_category_name text,
  product_category_name_english text
);

-- Rebuild the DW model cleanly.
DROP SCHEMA IF EXISTS dw CASCADE;
CREATE SCHEMA dw;

-- Staging tables: typed, standardized versions of the raw CSV tables.
CREATE TABLE IF NOT EXISTS staging.orders (
  order_id text PRIMARY KEY, customer_id text NOT NULL, order_status text NOT NULL,
  purchase_timestamp timestamp, approved_at timestamp,
  delivered_carrier_date timestamp, delivered_customer_date timestamp,
  estimated_delivery_date timestamp
);
CREATE TABLE IF NOT EXISTS staging.order_items (
  order_id text NOT NULL, order_item_id integer NOT NULL, product_id text NOT NULL,
  seller_id text NOT NULL, shipping_limit_date timestamp,
  price numeric(12,2), freight_value numeric(12,2),
  PRIMARY KEY(order_id, order_item_id)
);
CREATE TABLE IF NOT EXISTS staging.order_payments (
  order_id text NOT NULL, payment_sequential integer, payment_type text,
  payment_installments integer, payment_value numeric(12,2)
);
CREATE TABLE IF NOT EXISTS staging.order_reviews (
  review_id text, order_id text NOT NULL, review_score integer,
  review_comment_title text, review_comment_message text,
  review_creation_date timestamp, review_answer_timestamp timestamp
);
CREATE TABLE IF NOT EXISTS staging.customers (
  customer_id text PRIMARY KEY, customer_unique_id text,
  customer_zip_code_prefix text, customer_city text, customer_state text
);
CREATE TABLE IF NOT EXISTS staging.sellers (
  seller_id text PRIMARY KEY, seller_zip_code_prefix text,
  seller_city text, seller_state text
);
CREATE TABLE IF NOT EXISTS staging.products (
  product_id text PRIMARY KEY, product_category_name text,
  product_name_length integer, product_description_length integer,
  product_photos_qty integer, product_weight_g integer,
  product_length_cm integer, product_height_cm integer, product_width_cm integer
);
CREATE TABLE IF NOT EXISTS staging.category_translation (
  product_category_name text PRIMARY KEY, product_category_name_english text
);

-- One shared geography dimension; customer and seller roles are separate FKs.
CREATE TABLE dw.dim_geography (
  geography_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  zip_code_prefix text NOT NULL,
  city text NOT NULL,
  state char(2) NOT NULL,
  CONSTRAINT uq_geography UNIQUE(zip_code_prefix, city, state)
);
CREATE TABLE dw.dim_date (
  date_key integer PRIMARY KEY,
  full_date date NOT NULL UNIQUE,
  day integer NOT NULL, day_of_week integer NOT NULL, day_name text NOT NULL,
  month integer NOT NULL, month_name text NOT NULL, quarter integer NOT NULL, year integer NOT NULL
);
CREATE TABLE dw.dim_customer (
  customer_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id text NOT NULL UNIQUE, customer_unique_id text,
  geography_key integer REFERENCES dw.dim_geography(geography_key)
);
CREATE TABLE dw.dim_seller (
  seller_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  seller_id text NOT NULL UNIQUE,
  geography_key integer REFERENCES dw.dim_geography(geography_key)
);
CREATE TABLE dw.dim_product (
  product_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id text NOT NULL UNIQUE,
  product_category_name text,
  product_category_name_english text NOT NULL DEFAULT 'Unknown',
  product_name_length integer, product_description_length integer,
  product_photos_qty integer, product_weight_g integer,
  product_length_cm integer, product_height_cm integer, product_width_cm integer
);
CREATE TABLE dw.dim_order_status (
  status_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_status text NOT NULL UNIQUE
);

CREATE TABLE dw.fact_sales (
  sales_key bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id text NOT NULL, order_item_id integer NOT NULL,
  purchase_date_key integer REFERENCES dw.dim_date(date_key),
  approved_date_key integer REFERENCES dw.dim_date(date_key),
  carrier_date_key integer REFERENCES dw.dim_date(date_key),
  delivery_date_key integer REFERENCES dw.dim_date(date_key),
  estimated_date_key integer REFERENCES dw.dim_date(date_key),
  shipping_limit_date_key integer REFERENCES dw.dim_date(date_key),
  customer_key integer NOT NULL REFERENCES dw.dim_customer(customer_key),
  seller_key integer NOT NULL REFERENCES dw.dim_seller(seller_key),
  product_key integer NOT NULL REFERENCES dw.dim_product(product_key),
  status_key integer NOT NULL REFERENCES dw.dim_order_status(status_key),
  customer_geography_key integer REFERENCES dw.dim_geography(geography_key),
  seller_geography_key integer REFERENCES dw.dim_geography(geography_key),
  price numeric(12,2) NOT NULL CHECK(price >= 0),
  freight_value numeric(12,2) NOT NULL CHECK(freight_value >= 0),
  delivery_delay_days integer,
  delay_days integer,
  review_score integer CHECK(review_score BETWEEN 1 AND 5),
  CONSTRAINT uq_fact_order_item UNIQUE(order_id, order_item_id)
);

-- Rejected source sales lines with an explicit reason; retained for auditability.
CREATE TABLE dw.etl_rejects (
  reject_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id text, order_item_id integer, reject_reason text NOT NULL,
  rejected_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE dw.etl_audit (
  audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  process_name text NOT NULL, source_rows bigint NOT NULL,
  loaded_rows bigint NOT NULL, rejected_rows bigint NOT NULL,
  run_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK(source_rows = loaded_rows + rejected_rows)
);
CREATE TABLE dw.quality_checks (
  check_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  defect_name text NOT NULL, defect_count bigint NOT NULL,
  treatment_rule text NOT NULL, checked_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Model output: dissatisfaction score per order, written back by the ML script.
CREATE TABLE dw.score_mecontentement (
  order_id text NOT NULL,
  probability numeric(8,7) NOT NULL CHECK(probability BETWEEN 0 AND 1),
  predicted_class integer NOT NULL CHECK(predicted_class IN (0,1)),
  calculation_date timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  -- True when the customer had already answered the survey before receiving the parcel.
  already_reviewed boolean NOT NULL DEFAULT false,
  -- No foreign key: order_id is not unique in fact_sales.
  PRIMARY KEY(order_id, calculation_date)
);

CREATE INDEX ix_fact_purchase_date ON dw.fact_sales(purchase_date_key);
CREATE INDEX ix_fact_customer_geo ON dw.fact_sales(customer_geography_key);
CREATE INDEX ix_fact_seller_geo ON dw.fact_sales(seller_geography_key);
CREATE INDEX ix_fact_product ON dw.fact_sales(product_key);
CREATE INDEX ix_fact_order ON dw.fact_sales(order_id);
COMMIT;
