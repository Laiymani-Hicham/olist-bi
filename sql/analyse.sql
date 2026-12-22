-- OLIST BI - ANALYTICAL QUERIES
-- Important: order-level measures are aggregated once per order to avoid
-- multiplying delivery delay and review score by the number of items.

-- 1. Monthly revenue, orders, average basket, and previous-month comparison.
WITH monthly AS (
    SELECT
        DATE_TRUNC('month', d.full_date)::date AS sales_month,
        COUNT(DISTINCT f.order_id) AS total_orders,
        SUM(f.price) AS revenue
    FROM dw.fact_sales f
    JOIN dw.dim_date d
        ON d.date_key = f.purchase_date_key
    GROUP BY DATE_TRUNC('month', d.full_date)::date
)
SELECT
    sales_month,
    total_orders,
    ROUND(revenue, 2) AS revenue,
    ROUND(revenue / NULLIF(total_orders, 0), 2) AS average_basket,
    LAG(ROUND(revenue, 2)) OVER (ORDER BY sales_month) AS previous_month_revenue,
    ROUND(
        100 * (
            revenue - LAG(revenue) OVER (ORDER BY sales_month)
        ) / NULLIF(LAG(revenue) OVER (ORDER BY sales_month), 0),
        2
    ) AS revenue_change_pct
FROM monthly
ORDER BY sales_month;


-- 2. Top 10 categories and share of total revenue.
WITH category_sales AS (
    SELECT
        COALESCE(p.product_category_name_english, 'Unknown') AS category,
        SUM(f.price) AS revenue
    FROM dw.fact_sales f
    JOIN dw.dim_product p
        USING (product_key)
    GROUP BY p.product_category_name_english
)
SELECT
    category,
    ROUND(revenue, 2) AS revenue,
    ROUND(
        100 * revenue / NULLIF(SUM(revenue) OVER (), 0),
        2
    ) AS revenue_share_pct
FROM category_sales
ORDER BY revenue DESC
LIMIT 10;


-- 3. Revenue by customer state and category, with subtotals (ROLLUP).
SELECT
    CASE WHEN GROUPING(g.state) = 1 THEN 'TOTAL' ELSE g.state END AS customer_state,
    CASE WHEN GROUPING(p.product_category_name_english) = 1
         THEN 'All categories' ELSE p.product_category_name_english END AS category,
    ROUND(SUM(f.price), 2) AS revenue,
    GROUPING(g.state) AS state_subtotal,
    GROUPING(p.product_category_name_english) AS category_subtotal
FROM dw.fact_sales f
JOIN dw.dim_geography g
    ON g.geography_key = f.customer_geography_key
JOIN dw.dim_product p
    ON p.product_key = f.product_key
GROUP BY ROLLUP (g.state, p.product_category_name_english)
ORDER BY
    GROUPING(g.state),
    g.state,
    GROUPING(p.product_category_name_english),
    revenue DESC;


-- 4. Average delivery time and late-order rate by customer state.
WITH order_level AS (
    SELECT
        f.order_id,
        MAX(f.delivery_delay_days) AS delivery_delay_days,
        MAX(f.delay_days) AS delay_days,
        MAX(f.customer_geography_key) AS customer_geography_key
    FROM dw.fact_sales f
    GROUP BY f.order_id
)
SELECT
    g.state,
    ROUND(AVG(o.delivery_delay_days), 2) AS avg_delivery_days,
    COUNT(*) FILTER (WHERE o.delay_days > 0) AS late_orders,
    COUNT(*) FILTER (WHERE o.delay_days IS NOT NULL) AS delivered_orders,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE o.delay_days > 0)
        / NULLIF(COUNT(*) FILTER (WHERE o.delay_days IS NOT NULL), 0),
        2
    ) AS late_rate_pct
FROM order_level o
JOIN dw.dim_geography g
    ON g.geography_key = o.customer_geography_key
GROUP BY g.state
ORDER BY late_rate_pct DESC;


-- 5. Five worst-served states (highest late-order rate).
WITH order_level AS (
    SELECT
        f.order_id,
        MAX(f.delay_days) AS delay_days,
        MAX(f.customer_geography_key) AS geography_key
    FROM dw.fact_sales f
    GROUP BY f.order_id
)
SELECT
    g.state,
    COUNT(*) FILTER (WHERE o.delay_days > 0) AS late_orders,
    COUNT(*) FILTER (WHERE o.delay_days IS NOT NULL) AS delivered_orders,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE o.delay_days > 0)
        / NULLIF(COUNT(*) FILTER (WHERE o.delay_days IS NOT NULL), 0),
        2
    ) AS late_rate_pct
FROM order_level o
JOIN dw.dim_geography g
    USING (geography_key)
GROUP BY g.state
HAVING COUNT(*) FILTER (WHERE o.delay_days IS NOT NULL) > 0
ORDER BY late_rate_pct DESC
LIMIT 5;


-- 6. Average review by on-time vs late delivery.
WITH orders AS (
    SELECT
        order_id,
        MAX(delay_days) AS delay_days,
        MAX(review_score) AS review_score
    FROM dw.fact_sales
    GROUP BY order_id
)
SELECT
    CASE
        WHEN delay_days > 0 THEN 'Late'
        WHEN delay_days <= 0 THEN 'On time / early'
    END AS delivery_status,
    COUNT(*) AS orders,
    ROUND(AVG(review_score::numeric), 2) AS average_review
FROM orders
WHERE delay_days IS NOT NULL
  AND review_score IS NOT NULL
GROUP BY 1
ORDER BY 1;


-- 7. Average review by delay bands.
WITH orders AS (
    SELECT
        order_id,
        MAX(delay_days) AS delay_days,
        MAX(review_score) AS review_score
    FROM dw.fact_sales
    GROUP BY order_id
)
SELECT
    CASE
        WHEN delay_days <= 0 THEN 'On time / early'
        WHEN delay_days BETWEEN 1 AND 3 THEN '1-3 days'
        WHEN delay_days BETWEEN 4 AND 7 THEN '4-7 days'
        ELSE 'More than 7 days'
    END AS delay_band,
    COUNT(*) AS orders,
    ROUND(AVG(review_score::numeric), 2) AS average_review
FROM orders
WHERE delay_days IS NOT NULL
  AND review_score IS NOT NULL
GROUP BY 1
ORDER BY MIN(delay_days);


-- 8. Seller revenue ranking within each seller state using RANK.
WITH seller_sales AS (
    SELECT
        s.seller_id,
        g.state AS seller_state,
        COUNT(DISTINCT f.order_id) AS total_orders,
        SUM(f.price) AS revenue
    FROM dw.fact_sales f
    JOIN dw.dim_seller s
        USING (seller_key)
    JOIN dw.dim_geography g
        ON g.geography_key = f.seller_geography_key
    GROUP BY s.seller_id, g.state
)
SELECT
    seller_id,
    seller_state,
    total_orders,
    ROUND(revenue, 2) AS revenue,
    RANK() OVER (
        PARTITION BY seller_state
        ORDER BY revenue DESC
    ) AS state_revenue_rank
FROM seller_sales
ORDER BY seller_state, state_revenue_rank;


-- 9. Sellers with at least 20 orders and average review below 3.
WITH order_seller_review AS (
    SELECT
        f.order_id,
        f.seller_key,
        MAX(f.seller_geography_key) AS geography_key,
        MAX(f.review_score) AS review_score
    FROM dw.fact_sales f
    GROUP BY f.order_id, f.seller_key
),
seller_metrics AS (
    SELECT
        s.seller_id,
        g.state AS seller_state,
        COUNT(*) AS total_orders,
        AVG(osr.review_score::numeric) AS average_review
    FROM order_seller_review osr
    JOIN dw.dim_seller s
        USING (seller_key)
    JOIN dw.dim_geography g
        ON g.geography_key = osr.geography_key
    GROUP BY s.seller_id, g.state
)
SELECT
    seller_id,
    seller_state,
    total_orders,
    ROUND(average_review, 2) AS average_review
FROM seller_metrics
WHERE total_orders >= 20
  AND average_review < 3
ORDER BY average_review, total_orders DESC;


-- 10. Executive KPI snapshot.
-- Revenue and order count are calculated from sales lines.
-- Delivery and review indicators are calculated once per order.
WITH orders AS (
    SELECT
        order_id,
        MAX(delay_days) AS delay_days,
        MAX(review_score) AS review_score
    FROM dw.fact_sales
    GROUP BY order_id
),
sales AS (
    SELECT
        SUM(price) AS revenue,
        COUNT(DISTINCT order_id) AS total_orders
    FROM dw.fact_sales
),
order_kpis AS (
    SELECT
        COUNT(*) FILTER (WHERE delay_days > 0) AS late_orders,
        COUNT(*) FILTER (WHERE delay_days IS NOT NULL) AS delivered_orders,
        AVG(review_score::numeric) AS average_review
    FROM orders
)
SELECT
    ROUND(s.revenue, 2) AS revenue,
    s.total_orders,
    ROUND(s.revenue / NULLIF(s.total_orders, 0), 2) AS average_basket,
    ROUND(
        100.0 * k.late_orders / NULLIF(k.delivered_orders, 0),
        2
    ) AS late_rate_pct,
    ROUND(k.average_review, 2) AS average_review
FROM sales s
CROSS JOIN order_kpis k;
