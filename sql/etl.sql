-- OLIST BI - ETL SCRIPT
-- Prerequisite: the CSV files are in data/.
-- Execute after creation.sql. Re-running reloads src, staging and dw; model scores are kept.
\set ON_ERROR_STOP on
BEGIN;

-- Load the raw files. Run with psql from the repository root (\copy uses relative paths).
TRUNCATE TABLE src.orders, src.order_items, src.order_payments, src.order_reviews, src.customers, src.sellers, src.products, src.category_translation;
\copy src.orders FROM 'data/olist_orders_dataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy src.order_items FROM 'data/olist_order_items_dataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy src.order_payments FROM 'data/olist_order_payments_dataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy src.order_reviews FROM 'data/olist_order_reviews_dataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy src.customers FROM 'data/olist_customers_dataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy src.sellers FROM 'data/olist_sellers_dataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy src.products FROM 'data/olist_products_dataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy src.category_translation FROM 'data/product_category_name_translation.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')

TRUNCATE TABLE
  staging.order_reviews, staging.order_payments, staging.order_items,
  staging.orders, staging.customers, staging.sellers, staging.products,
  staging.category_translation;

INSERT INTO staging.orders
SELECT order_id, customer_id, order_status,
       NULLIF(order_purchase_timestamp,'')::timestamp,
       NULLIF(order_approved_at,'')::timestamp,
       NULLIF(order_delivered_carrier_date,'')::timestamp,
       NULLIF(order_delivered_customer_date,'')::timestamp,
       NULLIF(order_estimated_delivery_date,'')::timestamp
FROM src.orders;

INSERT INTO staging.order_items
SELECT order_id, NULLIF(order_item_id,'')::integer, product_id, seller_id,
       NULLIF(shipping_limit_date,'')::timestamp,
       NULLIF(price,'')::numeric(12,2), NULLIF(freight_value,'')::numeric(12,2)
FROM src.order_items;

INSERT INTO staging.order_payments
SELECT order_id, NULLIF(payment_sequential,'')::integer, payment_type,
       NULLIF(payment_installments,'')::integer, NULLIF(payment_value,'')::numeric(12,2)
FROM src.order_payments;

INSERT INTO staging.order_reviews
SELECT review_id, order_id, NULLIF(review_score,'')::integer,
       review_comment_title, review_comment_message,
       NULLIF(review_creation_date,'')::timestamp,
       NULLIF(review_answer_timestamp,'')::timestamp
FROM src.order_reviews;

INSERT INTO staging.customers
SELECT customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
FROM src.customers;

INSERT INTO staging.sellers
SELECT seller_id, seller_zip_code_prefix, seller_city, seller_state
FROM src.sellers;

INSERT INTO staging.products
SELECT product_id, NULLIF(product_category_name,''),
       NULLIF(product_name_lenght,'')::integer,
       NULLIF(product_description_lenght,'')::integer,
       NULLIF(product_photos_qty,'')::integer,
       NULLIF(product_weight_g,'')::integer,
       NULLIF(product_length_cm,'')::integer,
       NULLIF(product_height_cm,'')::integer,
       NULLIF(product_width_cm,'')::integer
FROM src.products;

INSERT INTO staging.category_translation
SELECT product_category_name, product_category_name_english
FROM src.category_translation;

-- Reload the warehouse. TRUNCATE preserves the schema and constraints.
TRUNCATE TABLE dw.fact_sales, dw.dim_customer, dw.dim_seller,
  dw.dim_product, dw.dim_order_status, dw.dim_date, dw.dim_geography,
  dw.etl_rejects, dw.etl_audit, dw.quality_checks RESTART IDENTITY CASCADE;

-- Geography is conformed: one row per unique postal-prefix/city/state combination.
INSERT INTO dw.dim_geography(zip_code_prefix, city, state, region)
SELECT DISTINCT COALESCE(zip,'Unknown'), COALESCE(city,'Unknown'), COALESCE(state,'??'),
       CASE
         WHEN state IN ('AC','AM','AP','PA','RO','RR','TO') THEN 'Norte'
         WHEN state IN ('AL','BA','CE','MA','PB','PE','PI','RN','SE') THEN 'Nordeste'
         WHEN state IN ('DF','GO','MS','MT') THEN 'Centro-Oeste'
         WHEN state IN ('ES','MG','RJ','SP') THEN 'Sudeste'
         WHEN state IN ('PR','RS','SC') THEN 'Sul'
         ELSE 'Unknown'
       END
FROM (
  SELECT customer_zip_code_prefix zip, customer_city city, customer_state state FROM staging.customers
  UNION
  SELECT seller_zip_code_prefix, seller_city, seller_state FROM staging.sellers
) g
WHERE COALESCE(state,'') <> ''
ON CONFLICT DO NOTHING;

-- Calendar covers every role-playing date.
WITH all_dates AS (
  SELECT purchase_timestamp::date d FROM staging.orders
  UNION SELECT approved_at::date FROM staging.orders
  UNION SELECT delivered_carrier_date::date FROM staging.orders
  UNION SELECT delivered_customer_date::date FROM staging.orders
  UNION SELECT estimated_delivery_date::date FROM staging.orders
  UNION SELECT shipping_limit_date::date FROM staging.order_items
), bounds AS (
  SELECT MIN(d) min_d, MAX(d) max_d FROM all_dates WHERE d IS NOT NULL
), calendar AS (
  SELECT generate_series(min_d, max_d, interval '1 day')::date d FROM bounds
)
INSERT INTO dw.dim_date
SELECT TO_CHAR(d,'YYYYMMDD')::integer, d,
       EXTRACT(DAY FROM d)::integer, EXTRACT(ISODOW FROM d)::integer,
       TO_CHAR(d,'FMDay'), EXTRACT(MONTH FROM d)::integer,
       TO_CHAR(d,'FMMonth'), EXTRACT(QUARTER FROM d)::integer,
       EXTRACT(YEAR FROM d)::integer
FROM calendar;

-- One row per real person. customer_id changes with every order.
INSERT INTO dw.dim_customer(customer_unique_id)
SELECT DISTINCT customer_unique_id
FROM staging.customers
WHERE customer_unique_id IS NOT NULL;

INSERT INTO dw.dim_seller(seller_id)
SELECT seller_id
FROM staging.sellers;

INSERT INTO dw.dim_product(
 product_id, product_category_name, product_category_name_english,
 product_name_length, product_description_length, product_photos_qty,
 product_weight_g, product_length_cm, product_height_cm, product_width_cm)
SELECT p.product_id, p.product_category_name,
       COALESCE(NULLIF(t.product_category_name_english,''), p.product_category_name, 'Unknown'),
       p.product_name_length, p.product_description_length, p.product_photos_qty,
       p.product_weight_g, p.product_length_cm, p.product_height_cm,
       p.product_width_cm
FROM staging.products p
LEFT JOIN staging.category_translation t
 ON p.product_category_name=t.product_category_name;

INSERT INTO dw.dim_order_status(order_status)
SELECT DISTINCT order_status FROM staging.orders WHERE order_status IS NOT NULL;

-- Select exactly one review per order: most recent creation timestamp,
-- then most recent answer, then review_id as deterministic tie-breaker.
CREATE TEMP TABLE tmp_one_review ON COMMIT DROP AS
SELECT order_id, review_score
FROM (
 SELECT order_id, review_score,
        ROW_NUMBER() OVER(
          PARTITION BY order_id
          ORDER BY review_creation_date DESC NULLS LAST,
                   review_answer_timestamp DESC NULLS LAST, review_id DESC
        ) rn
 FROM staging.order_reviews
 WHERE review_score BETWEEN 1 AND 5
) r
WHERE rn=1;

-- Reject only structurally invalid sales lines (missing required dimension links
-- or invalid numeric measures). Missing delivery dates are valid and remain NULL.
INSERT INTO dw.etl_rejects(order_id, order_item_id, reject_reason)
SELECT oi.order_id, oi.order_item_id,
       CONCAT_WS('; ',
         CASE WHEN o.order_id IS NULL THEN 'order_not_found' END,
         CASE WHEN c.customer_key IS NULL THEN 'customer_not_found' END,
         CASE WHEN s.seller_key IS NULL THEN 'seller_not_found' END,
         CASE WHEN p.product_key IS NULL THEN 'product_not_found' END,
         CASE WHEN st.status_key IS NULL THEN 'status_not_found' END,
         CASE WHEN oi.price IS NULL OR oi.price < 0 THEN 'invalid_price' END,
         CASE WHEN oi.freight_value IS NULL OR oi.freight_value < 0 THEN 'invalid_freight' END
       )
FROM staging.order_items oi
LEFT JOIN staging.orders o ON o.order_id=oi.order_id
LEFT JOIN staging.customers sc ON sc.customer_id=o.customer_id
LEFT JOIN dw.dim_customer c ON c.customer_unique_id=sc.customer_unique_id
LEFT JOIN dw.dim_seller s ON s.seller_id=oi.seller_id
LEFT JOIN dw.dim_product p ON p.product_id=oi.product_id
LEFT JOIN dw.dim_order_status st ON st.order_status=o.order_status
WHERE o.order_id IS NULL OR c.customer_key IS NULL OR s.seller_key IS NULL
   OR p.product_key IS NULL OR st.status_key IS NULL
   OR oi.price IS NULL OR oi.price < 0
   OR oi.freight_value IS NULL OR oi.freight_value < 0;

-- Fact table: one row per order item. Reviews are pre-aggregated to one/order.
INSERT INTO dw.fact_sales(
 order_id, order_item_id,
 purchase_date_key, approved_date_key, carrier_date_key,
 delivery_date_key, estimated_date_key, shipping_limit_date_key,
 customer_key, seller_key, product_key, status_key,
 customer_geography_key, seller_geography_key,
 price, freight_value, delivery_delay_days, delay_days, review_score)
SELECT
 oi.order_id, oi.order_item_id,
 TO_CHAR(o.purchase_timestamp::date,'YYYYMMDD')::integer,
 TO_CHAR(o.approved_at::date,'YYYYMMDD')::integer,
 TO_CHAR(o.delivered_carrier_date::date,'YYYYMMDD')::integer,
 TO_CHAR(o.delivered_customer_date::date,'YYYYMMDD')::integer,
 TO_CHAR(o.estimated_delivery_date::date,'YYYYMMDD')::integer,
 TO_CHAR(oi.shipping_limit_date::date,'YYYYMMDD')::integer,
 c.customer_key, s.seller_key, p.product_key, st.status_key,
 cg.geography_key, sg.geography_key,
 oi.price, oi.freight_value,
 CASE WHEN o.delivered_customer_date IS NOT NULL AND o.purchase_timestamp IS NOT NULL
      THEN o.delivered_customer_date::date-o.purchase_timestamp::date END,
 CASE WHEN o.delivered_customer_date IS NOT NULL AND o.estimated_delivery_date IS NOT NULL
      THEN o.delivered_customer_date::date-o.estimated_delivery_date::date END,
 r.review_score
FROM staging.order_items oi
JOIN staging.orders o ON o.order_id=oi.order_id
JOIN staging.customers sc ON sc.customer_id=o.customer_id
JOIN dw.dim_customer c ON c.customer_unique_id=sc.customer_unique_id
JOIN staging.sellers ss ON ss.seller_id=oi.seller_id
JOIN dw.dim_seller s ON s.seller_id=oi.seller_id
LEFT JOIN dw.dim_geography cg
 ON cg.zip_code_prefix=COALESCE(sc.customer_zip_code_prefix,'Unknown')
AND cg.city=COALESCE(sc.customer_city,'Unknown')
AND cg.state=COALESCE(sc.customer_state,'??')
LEFT JOIN dw.dim_geography sg
 ON sg.zip_code_prefix=COALESCE(ss.seller_zip_code_prefix,'Unknown')
AND sg.city=COALESCE(ss.seller_city,'Unknown')
AND sg.state=COALESCE(ss.seller_state,'??')
JOIN dw.dim_product p ON p.product_id=oi.product_id
JOIN dw.dim_order_status st ON st.order_status=o.order_status
LEFT JOIN tmp_one_review r ON r.order_id=o.order_id
WHERE oi.price IS NOT NULL AND oi.price >= 0
  AND oi.freight_value IS NOT NULL AND oi.freight_value >= 0;

-- Reconciliation proof at item grain.
INSERT INTO dw.etl_audit(process_name, source_rows, loaded_rows, rejected_rows)
SELECT 'fact_sales_order_items',
       (SELECT COUNT(*) FROM src.order_items),
       (SELECT COUNT(*) FROM dw.fact_sales),
       (SELECT COUNT(*) FROM dw.etl_rejects);

-- Required quality-control results and documented treatment.
INSERT INTO dw.quality_checks(defect_name, defect_count, treatment_rule)
SELECT 'orders_without_delivery_date', COUNT(*),
       'Keep delivery date NULL; do not invent a date.'
FROM staging.orders WHERE delivered_customer_date IS NULL
UNION ALL
SELECT 'products_without_category', COUNT(*),
       'Keep the product; use Unknown for the English category.'
FROM staging.products WHERE product_category_name IS NULL OR product_category_name=''
UNION ALL
SELECT 'products_without_translation', COUNT(*),
       'Keep the Portuguese category name.'
FROM staging.products p
WHERE p.product_category_name IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM staging.category_translation t
                  WHERE t.product_category_name=p.product_category_name)
UNION ALL
SELECT 'orders_with_multiple_reviews', COUNT(*),
       'Keep the latest review_creation_date, then the latest answer.'
FROM (SELECT order_id FROM staging.order_reviews GROUP BY order_id HAVING COUNT(*)>1) x
UNION ALL
SELECT 'payment_item_amount_differences', COUNT(*),
       'Flag only; preserve source item and payment amounts.'
FROM (
 SELECT i.order_id
 FROM (SELECT order_id,SUM(price+freight_value) item_total FROM staging.order_items GROUP BY order_id) i
 JOIN (SELECT order_id,SUM(payment_value) paid_total FROM staging.order_payments GROUP BY order_id) p USING(order_id)
 WHERE ABS(i.item_total-p.paid_total)>0.01
) d;

COMMIT;

-- Post-load proof queries (must return equal source/loaded/rejected balance).
SELECT source_rows, loaded_rows, rejected_rows,
       source_rows = loaded_rows + rejected_rows AS reconciliation_ok
FROM dw.etl_audit
ORDER BY audit_id;

SELECT
 (SELECT ROUND(SUM(price),2) FROM dw.fact_sales) AS dw_revenue,
 (SELECT ROUND(SUM(price::numeric),2) FROM src.order_items) AS source_revenue,
 (SELECT ROUND(SUM(price),2) FROM dw.fact_sales)
 =
 (SELECT ROUND(SUM(price::numeric),2) FROM src.order_items) AS revenue_reconciliation_ok;
