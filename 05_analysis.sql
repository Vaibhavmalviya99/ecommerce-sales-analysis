-- Business questions.
-- Product revenue = SUM(price) of delivered orders. Freight is reported beside it and is not inside that total.
-- A customer is customer_unique_id. customer_id exists once per order.
-- Late = delivery calendar date after the estimated calendar date.
-- The trend window is January 2017 through August 2018. Months outside it are incomplete.
-- Category = English name, otherwise the Portuguese name, otherwise unknown.
SET search_path TO olist, public;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM data_quality_log) THEN
        RAISE EXCEPTION 'data_quality_log is empty. Run 03_data_quality.sql before analysis.';
    END IF;
    IF EXISTS (SELECT 1 FROM data_quality_log WHERE NOT passed) THEN
        RAISE EXCEPTION 'data_quality_log has failing checks. Fix those before analysis.';
    END IF;
END $$;

SELECT 'Q1' AS query,
       'Monthly product revenue, freight, basket size, month-over-month and year-over-year growth' AS definition;

WITH months AS (
    SELECT generate_series(DATE '2017-01-01', DATE '2018-08-01', INTERVAL '1 month')::date AS month
),
monthly AS (
    SELECT date_trunc('month', order_purchase_timestamp)::date AS month,
           COUNT(*) AS orders,
           SUM(items) AS items,
           SUM(items_revenue) AS revenue,
           SUM(freight) AS freight
    FROM vw_order_revenue
    WHERE order_status = 'delivered'
      AND order_purchase_timestamp >= TIMESTAMP '2017-01-01'
      AND order_purchase_timestamp <  TIMESTAMP '2018-09-01'
    GROUP BY 1
)
SELECT m.month,
       COALESCE(a.orders, 0) AS orders,
       ROUND(COALESCE(a.revenue, 0), 2) AS product_revenue,
       ROUND(COALESCE(a.freight, 0), 2) AS freight,
       ROUND(a.revenue / NULLIF(a.orders, 0), 2) AS aov,
       ROUND((a.revenue + a.freight) / NULLIF(a.orders, 0), 2) AS aov_including_freight,
       ROUND(a.items::numeric / NULLIF(a.orders, 0), 2) AS items_per_order,
       ROUND(100.0 * (a.revenue - LAG(a.revenue) OVER (ORDER BY m.month))
             / NULLIF(LAG(a.revenue) OVER (ORDER BY m.month), 0), 1) AS mom_growth_pct,
       ROUND(100.0 * (a.revenue - LAG(a.revenue, 12) OVER (ORDER BY m.month))
             / NULLIF(LAG(a.revenue, 12) OVER (ORDER BY m.month), 0), 1) AS yoy_growth_pct
FROM months m
LEFT JOIN monthly a USING (month)
ORDER BY m.month;

SELECT 'Q2' AS query,
       'Top 10 categories by delivered product revenue. Share is of all categories, not of the top 10.' AS definition;

SELECT pr.category,
       COUNT(DISTINCT oi.order_id) AS orders,
       ROUND(SUM(oi.price), 2) AS product_revenue,
       ROUND(SUM(oi.freight_value), 2) AS freight,
       ROUND(100.0 * SUM(oi.price) / SUM(SUM(oi.price)) OVER (), 1) AS pct_of_product_revenue
FROM order_items oi
JOIN orders o ON o.order_id = oi.order_id
JOIN vw_product pr ON pr.product_id = oi.product_id
WHERE o.order_status = 'delivered'
GROUP BY pr.category
ORDER BY SUM(oi.price) DESC
LIMIT 10;

SELECT 'Q3' AS query,
       'Top 3 products inside each of the top 10 categories, using the same category names as Q2' AS definition;

WITH product_rev AS (
    SELECT pr.category,
           oi.product_id,
           SUM(oi.price) AS revenue
    FROM order_items oi
    JOIN orders o ON o.order_id = oi.order_id
    JOIN vw_product pr ON pr.product_id = oi.product_id
    WHERE o.order_status = 'delivered'
    GROUP BY pr.category, oi.product_id
),
category_rank AS (
    SELECT category,
           SUM(revenue) AS category_revenue,
           ROW_NUMBER() OVER (ORDER BY SUM(revenue) DESC, category) AS category_rn
    FROM product_rev
    GROUP BY category
),
ranked AS (
    SELECT p.category,
           p.product_id,
           p.revenue,
           c.category_revenue,
           ROW_NUMBER() OVER (PARTITION BY p.category ORDER BY p.revenue DESC, p.product_id) AS rn
    FROM product_rev p
    JOIN category_rank c USING (category)
    WHERE c.category_rn <= 10
)
SELECT category,
       product_id,
       ROUND(revenue, 2) AS product_revenue,
       rn
FROM ranked
WHERE rn <= 3
ORDER BY category_revenue DESC, rn;

SELECT 'Q4' AS query,
       'Delivered product revenue and freight by customer state' AS definition;

SELECT customer_state,
       COUNT(*) AS orders,
       COUNT(DISTINCT customer_unique_id) AS customers,
       ROUND(SUM(items_revenue), 2) AS product_revenue,
       ROUND(SUM(freight), 2) AS freight,
       ROUND(100.0 * SUM(freight) / NULLIF(SUM(items_revenue), 0), 1) AS freight_pct_of_product,
       ROUND(100.0 * SUM(items_revenue) / SUM(SUM(items_revenue)) OVER (), 1) AS pct_of_product_revenue
FROM vw_order_revenue
WHERE order_status = 'delivered'
GROUP BY customer_state
ORDER BY SUM(items_revenue) DESC;

SELECT 'Q5' AS query,
       'Payment mix of delivered orders. An order with two methods is counted in each. avg_installments averages payment rows.' AS definition;

SELECT p.payment_type,
       COUNT(*) AS payment_rows,
       COUNT(DISTINCT p.order_id) AS orders,
       ROUND(SUM(p.payment_value), 2) AS payment_value,
       ROUND(100.0 * SUM(p.payment_value) / SUM(SUM(p.payment_value)) OVER (), 1) AS pct_of_payment_value,
       ROUND(AVG(p.payment_installments), 1) AS avg_installments
FROM order_payments p
JOIN orders o ON o.order_id = p.order_id
WHERE o.order_status = 'delivered'
GROUP BY p.payment_type
ORDER BY SUM(p.payment_value) DESC;

SELECT 'Q5b' AS query,
       'Delivered orders paid with more than one payment method' AS definition;

SELECT COUNT(*) AS delivered_orders_with_multiple_methods
FROM (
    SELECT p.order_id
    FROM order_payments p
    JOIN orders o ON o.order_id = p.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY p.order_id
    HAVING COUNT(DISTINCT p.payment_type) > 1
) s;

SELECT 'Q6' AS query,
       'Calendar delivery days and late rate by state, for states with 100 or more delivered orders' AS definition;

SELECT customer_state,
       COUNT(*) AS orders,
       ROUND(AVG(delivery_days), 1) AS avg_delivery_days,
       ROUND(100.0 * AVG(is_late::int), 1) AS pct_late
FROM vw_order_revenue
WHERE order_status = 'delivered'
  AND is_late IS NOT NULL
  AND delivery_days >= 0
GROUP BY customer_state
HAVING COUNT(*) >= 100
ORDER BY AVG(is_late::int) DESC, customer_state;

SELECT 'Q6b' AS query,
       'Elapsed days from purchase to approval, approval to carrier, and carrier to customer. Out-of-order timestamps are counted and excluded from the averages.' AS definition;

SELECT COUNT(*) AS delivered_with_all_timestamps,
       COUNT(*) FILTER (
           WHERE order_approved_at >= order_purchase_timestamp
             AND order_delivered_carrier_date >= order_approved_at
             AND order_delivered_customer_date >= order_delivered_carrier_date
       ) AS used_in_averages,
       ROUND((AVG(EXTRACT(EPOCH FROM (order_approved_at - order_purchase_timestamp)) / 86400) FILTER (
           WHERE order_approved_at >= order_purchase_timestamp
             AND order_delivered_carrier_date >= order_approved_at
             AND order_delivered_customer_date >= order_delivered_carrier_date
       ))::numeric, 2) AS avg_days_purchase_to_approval,
       ROUND((AVG(EXTRACT(EPOCH FROM (order_delivered_carrier_date - order_approved_at)) / 86400) FILTER (
           WHERE order_approved_at >= order_purchase_timestamp
             AND order_delivered_carrier_date >= order_approved_at
             AND order_delivered_customer_date >= order_delivered_carrier_date
       ))::numeric, 2) AS avg_days_approval_to_carrier,
       ROUND((AVG(EXTRACT(EPOCH FROM (order_delivered_customer_date - order_delivered_carrier_date)) / 86400) FILTER (
           WHERE order_approved_at >= order_purchase_timestamp
             AND order_delivered_carrier_date >= order_approved_at
             AND order_delivered_customer_date >= order_delivered_carrier_date
       ))::numeric, 2) AS avg_days_carrier_to_customer
FROM orders
WHERE order_status = 'delivered'
  AND order_approved_at IS NOT NULL
  AND order_delivered_carrier_date IS NOT NULL
  AND order_delivered_customer_date IS NOT NULL;

SELECT 'Q6c' AS query,
       'Delivered items handed to the carrier after the seller shipping limit' AS definition;

SELECT COUNT(*) AS items_with_both_timestamps,
       COUNT(*) FILTER (WHERE o.order_delivered_carrier_date > oi.shipping_limit_date) AS handed_over_after_limit,
       ROUND(100.0 * COUNT(*) FILTER (WHERE o.order_delivered_carrier_date > oi.shipping_limit_date)
             / NULLIF(COUNT(*), 0), 1) AS pct_after_limit
FROM order_items oi
JOIN orders o ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_carrier_date IS NOT NULL
  AND oi.shipping_limit_date IS NOT NULL;

SELECT 'Q7' AS query,
       'Latest review score for on-time and late delivered orders. This is an association. Q7b and Q7d hold state and distance roughly fixed.' AS definition;

WITH latest_review AS (
    SELECT DISTINCT ON (order_id)
           order_id,
           review_score
    FROM order_reviews
    ORDER BY order_id,
             review_answer_timestamp DESC NULLS LAST,
             review_creation_date DESC NULLS LAST,
             review_key DESC
)
SELECT CASE WHEN v.is_late THEN 'late' ELSE 'on time' END AS delivery,
       COUNT(*) AS orders,
       ROUND(AVG(r.review_score), 2) AS avg_review_score
FROM vw_order_revenue v
JOIN latest_review r ON r.order_id = v.order_id
WHERE v.order_status = 'delivered'
  AND v.is_late IS NOT NULL
GROUP BY 1
ORDER BY 1;

SELECT 'Q7b' AS query,
       'The same score gap inside each state with at least 100 reviewed delivered orders' AS definition;

WITH latest_review AS (
    SELECT DISTINCT ON (order_id)
           order_id,
           review_score
    FROM order_reviews
    ORDER BY order_id,
             review_answer_timestamp DESC NULLS LAST,
             review_creation_date DESC NULLS LAST,
             review_key DESC
)
SELECT v.customer_state,
       COUNT(*) FILTER (WHERE NOT v.is_late) AS on_time_orders,
       ROUND(AVG(r.review_score) FILTER (WHERE NOT v.is_late), 2) AS on_time_score,
       COUNT(*) FILTER (WHERE v.is_late) AS late_orders,
       ROUND(AVG(r.review_score) FILTER (WHERE v.is_late), 2) AS late_score,
       ROUND(AVG(r.review_score) FILTER (WHERE NOT v.is_late)
           - AVG(r.review_score) FILTER (WHERE v.is_late), 2) AS score_gap
FROM vw_order_revenue v
JOIN latest_review r ON r.order_id = v.order_id
WHERE v.order_status = 'delivered'
  AND v.is_late IS NOT NULL
GROUP BY v.customer_state
HAVING COUNT(*) >= 100
ORDER BY score_gap DESC NULLS LAST, v.customer_state;

SELECT 'Q7c' AS query,
       'Share of reviews that include a comment, by score' AS definition;

SELECT review_score,
       COUNT(*) AS reviews,
       COUNT(*) FILTER (
           WHERE review_comment_message IS NOT NULL
             AND btrim(review_comment_message) <> ''
       ) AS with_comment,
       ROUND(100.0 * COUNT(*) FILTER (
           WHERE review_comment_message IS NOT NULL
             AND btrim(review_comment_message) <> ''
       ) / COUNT(*), 1) AS pct_with_comment
FROM order_reviews
GROUP BY review_score
ORDER BY review_score;

SELECT 'Q7d' AS query,
       'Latest-review gap inside seller-to-customer distance bands. An order is filed under its farthest item.' AS definition;

WITH latest_review AS (
    SELECT DISTINCT ON (order_id)
           order_id,
           review_score
    FROM order_reviews
    ORDER BY order_id,
             review_answer_timestamp DESC NULLS LAST,
             review_creation_date DESC NULLS LAST,
             review_key DESC
)
SELECT d.distance_band,
       COUNT(*) FILTER (WHERE NOT v.is_late) AS on_time_orders,
       ROUND(AVG(r.review_score) FILTER (WHERE NOT v.is_late), 2) AS on_time_score,
       COUNT(*) FILTER (WHERE v.is_late) AS late_orders,
       ROUND(AVG(r.review_score) FILTER (WHERE v.is_late), 2) AS late_score,
       ROUND(AVG(r.review_score) FILTER (WHERE NOT v.is_late)
           - AVG(r.review_score) FILTER (WHERE v.is_late), 2) AS score_gap
FROM vw_order_distance d
JOIN vw_order_revenue v ON v.order_id = d.order_id
JOIN latest_review r ON r.order_id = d.order_id
WHERE v.order_status = 'delivered'
  AND v.is_late IS NOT NULL
GROUP BY d.distance_band, d.band_order
ORDER BY d.band_order;

SELECT 'Q8' AS query,
       'How many sellers produce 80 percent of delivered product revenue' AS definition;

WITH seller_rev AS (
    SELECT oi.seller_id, SUM(oi.price) AS revenue
    FROM order_items oi
    JOIN orders o ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY oi.seller_id
),
cum AS (
    SELECT seller_id,
           revenue,
           ROW_NUMBER() OVER (ORDER BY revenue DESC, seller_id) AS rn,
           SUM(revenue) OVER (ORDER BY revenue DESC, seller_id)
               / SUM(revenue) OVER () AS cum_share,
           COUNT(*) OVER () AS total_sellers
    FROM seller_rev
)
SELECT COUNT(*) AS sellers_for_80pct_revenue,
       MAX(total_sellers) AS total_sellers,
       ROUND(100.0 * COUNT(*) / MAX(total_sellers), 1) AS pct_of_sellers
FROM cum
WHERE rn <= (SELECT MIN(rn) FROM cum WHERE cum_share >= 0.8);

SELECT 'Q9' AS query,
       'Customers with one delivered order and customers with two or more, by headcount and product revenue' AS definition;

WITH per_customer AS (
    SELECT customer_unique_id,
           COUNT(*) AS orders,
           SUM(items_revenue) AS revenue
    FROM vw_order_revenue
    WHERE order_status = 'delivered'
    GROUP BY customer_unique_id
)
SELECT CASE WHEN orders = 1 THEN '1 order' ELSE '2+ orders' END AS segment,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_customers,
       ROUND(SUM(revenue), 2) AS product_revenue,
       ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1) AS pct_of_product_revenue
FROM per_customer
GROUP BY 1
ORDER BY 1;

SELECT 'Q10' AS query,
       '2017 cohorts. pct_bought_in_month counts purchases in that month only. pct_bought_again_by_month counts anyone who purchased again in month 1 through N.' AS definition;

WITH first_order AS (
    SELECT customer_unique_id,
           date_trunc('month', MIN(order_purchase_timestamp))::date AS cohort
    FROM vw_order_revenue
    WHERE order_status = 'delivered'
    GROUP BY customer_unique_id
),
activity AS (
    SELECT DISTINCT
           f.cohort,
           v.customer_unique_id,
           ((EXTRACT(YEAR FROM v.order_purchase_timestamp) - EXTRACT(YEAR FROM f.cohort)) * 12
          + (EXTRACT(MONTH FROM v.order_purchase_timestamp) - EXTRACT(MONTH FROM f.cohort)))::int AS month_n
    FROM vw_order_revenue v
    JOIN first_order f ON f.customer_unique_id = v.customer_unique_id
    WHERE v.order_status = 'delivered'
      AND f.cohort >= DATE '2017-01-01'
      AND f.cohort < DATE '2018-01-01'
),
cohorts AS (
    SELECT cohort, COUNT(*) AS cohort_size
    FROM first_order
    WHERE cohort >= DATE '2017-01-01'
      AND cohort < DATE '2018-01-01'
    GROUP BY cohort
),
spine AS (
    SELECT c.cohort, g.month_n
    FROM cohorts c
    CROSS JOIN generate_series(0, 6) AS g(month_n)
),
in_month AS (
    SELECT cohort, month_n, COUNT(*) AS customers
    FROM activity
    WHERE month_n BETWEEN 0 AND 6
    GROUP BY cohort, month_n
),
returned_by AS (
    SELECT s.cohort,
           s.month_n,
           COUNT(DISTINCT a.customer_unique_id) AS customers
    FROM spine s
    JOIN activity a
      ON a.cohort = s.cohort
     AND a.month_n BETWEEN 1 AND s.month_n
    WHERE s.month_n BETWEEN 1 AND 6
    GROUP BY s.cohort, s.month_n
)
SELECT s.cohort,
       s.month_n,
       c.cohort_size,
       COALESCE(im.customers, 0) AS customers_who_bought_in_month,
       ROUND(100.0 * COALESCE(im.customers, 0) / c.cohort_size, 2) AS pct_bought_in_month,
       CASE
           WHEN s.month_n = 0 THEN NULL
           ELSE ROUND(100.0 * COALESCE(rb.customers, 0) / c.cohort_size, 2)
       END AS pct_bought_again_by_month
FROM spine s
JOIN cohorts c USING (cohort)
LEFT JOIN in_month im USING (cohort, month_n)
LEFT JOIN returned_by rb USING (cohort, month_n)
ORDER BY s.cohort, s.month_n;

SELECT 'Q11' AS query,
       'RFM on delivered orders. Quartile cut points keep tied customers in one score. Frequency is a 2+ order flag because a four-bin score would put almost everyone in one bin. Worth targeting is read from share of product revenue.' AS definition;

WITH base AS (
    SELECT customer_unique_id,
           MAX(order_purchase_timestamp) AS last_order,
           COUNT(*) AS frequency,
           SUM(items_revenue) AS monetary
    FROM vw_order_revenue
    WHERE order_status = 'delivered'
    GROUP BY customer_unique_id
),
ref AS (
    SELECT MAX(order_purchase_timestamp)::date AS ref_date
    FROM vw_order_revenue
    WHERE order_status = 'delivered'
),
scored_input AS (
    SELECT b.customer_unique_id,
           b.frequency,
           b.monetary,
           r.ref_date - b.last_order::date AS recency_days
    FROM base b
    CROSS JOIN ref r
),
cuts AS (
    SELECT percentile_cont(0.25) WITHIN GROUP (ORDER BY recency_days) AS r25,
           percentile_cont(0.50) WITHIN GROUP (ORDER BY recency_days) AS r50,
           percentile_cont(0.75) WITHIN GROUP (ORDER BY recency_days) AS r75,
           percentile_cont(0.25) WITHIN GROUP (ORDER BY monetary) AS m25,
           percentile_cont(0.50) WITHIN GROUP (ORDER BY monetary) AS m50,
           percentile_cont(0.75) WITHIN GROUP (ORDER BY monetary) AS m75
    FROM scored_input
),
segmented AS (
    SELECT s.*,
           CASE
               WHEN s.frequency >= 2 AND s.r_score >= 3 THEN 'Loyal'
               WHEN s.r_score = 4 AND s.m_score = 4 THEN 'Recent big spender'
               WHEN s.r_score = 1 AND s.m_score >= 3 THEN 'At risk (high value)'
               WHEN s.r_score = 1 THEN 'Lost / low value'
               ELSE 'Regular'
           END AS segment
    FROM (
        SELECT s.*,
               CASE
                   WHEN s.recency_days <= c.r25 THEN 4
                   WHEN s.recency_days <= c.r50 THEN 3
                   WHEN s.recency_days <= c.r75 THEN 2
                   ELSE 1
               END AS r_score,
               CASE
                   WHEN s.monetary >= c.m75 THEN 4
                   WHEN s.monetary >= c.m50 THEN 3
                   WHEN s.monetary >= c.m25 THEN 2
                   ELSE 1
               END AS m_score
        FROM scored_input s
        CROSS JOIN cuts c
    ) s
)
SELECT segment,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_customers,
       ROUND(SUM(monetary), 2) AS product_revenue,
       ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS pct_of_product_revenue,
       ROUND(AVG(monetary), 2) AS avg_spend,
       ROUND(AVG(recency_days), 0) AS avg_days_since_last_order
FROM segmented
GROUP BY segment
ORDER BY SUM(monetary) DESC;

SELECT 'Q12' AS query,
       'Canceled and unavailable orders. Most of them have no line items, so category is only meaningful where an item exists.' AS definition;

SELECT o.order_status,
       COUNT(*) AS orders,
       COUNT(*) FILTER (WHERE NOT EXISTS (
           SELECT 1 FROM order_items oi WHERE oi.order_id = o.order_id
       )) AS orders_without_items
FROM orders o
WHERE o.order_status IN ('canceled', 'unavailable')
GROUP BY o.order_status
ORDER BY o.order_status;

SELECT 'Q12b' AS query,
       'Canceled and unavailable orders by customer state' AS definition;

SELECT c.customer_state,
       COUNT(*) FILTER (WHERE o.order_status = 'canceled') AS canceled,
       COUNT(*) FILTER (WHERE o.order_status = 'unavailable') AS unavailable,
       COUNT(*) AS orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE o.order_status IN ('canceled', 'unavailable'))
             / COUNT(*), 1) AS pct_not_fulfilled
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
GROUP BY c.customer_state
HAVING COUNT(*) FILTER (WHERE o.order_status IN ('canceled', 'unavailable')) > 0
ORDER BY COUNT(*) FILTER (WHERE o.order_status IN ('canceled', 'unavailable')) DESC,
         c.customer_state;

SELECT 'Q12c' AS query,
       'Top categories among canceled and unavailable orders that have at least one item' AS definition;

SELECT pr.category,
       COUNT(DISTINCT o.order_id) FILTER (WHERE o.order_status = 'canceled') AS canceled_orders,
       COUNT(DISTINCT o.order_id) FILTER (WHERE o.order_status = 'unavailable') AS unavailable_orders
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
JOIN vw_product pr ON pr.product_id = oi.product_id
WHERE o.order_status IN ('canceled', 'unavailable')
GROUP BY pr.category
ORDER BY COUNT(DISTINCT o.order_id) DESC, pr.category
LIMIT 10;

SELECT 'Q13' AS query,
       'Delivered items with a seller-to-customer distance. Zips with no in-Brazil coordinate are excluded.' AS definition;

SELECT
    (SELECT COUNT(*)
     FROM order_items oi
     JOIN orders o ON o.order_id = oi.order_id
     WHERE o.order_status = 'delivered') AS delivered_items,
    (SELECT COUNT(*)
     FROM vw_item_distance
     WHERE order_status = 'delivered') AS delivered_items_with_distance;

SELECT 'Q13b' AS query,
       'Freight by item distance' AS definition;

SELECT CASE
           WHEN distance_km < 100 THEN '0-99 km'
           WHEN distance_km < 500 THEN '100-499 km'
           WHEN distance_km < 1000 THEN '500-999 km'
           ELSE '1000+ km'
       END AS distance_band,
       COUNT(*) AS items,
       ROUND(AVG(freight_value), 2) AS avg_freight,
       ROUND(AVG(price), 2) AS avg_item_price,
       ROUND(100.0 * SUM(freight_value) / NULLIF(SUM(price), 0), 1) AS freight_pct_of_product
FROM vw_item_distance
WHERE order_status = 'delivered'
GROUP BY 1
ORDER BY MIN(distance_km);

SELECT 'Q13c' AS query,
       'Delivery days and late rate by the order''s farthest item' AS definition;

SELECT d.distance_band,
       COUNT(*) AS orders,
       ROUND(AVG(v.delivery_days), 1) AS avg_delivery_days,
       ROUND(100.0 * AVG(v.is_late::int), 1) AS pct_late
FROM vw_order_distance d
JOIN vw_order_revenue v ON v.order_id = d.order_id
WHERE v.order_status = 'delivered'
  AND v.is_late IS NOT NULL
  AND v.delivery_days >= 0
GROUP BY d.distance_band, d.band_order
ORDER BY d.band_order;
