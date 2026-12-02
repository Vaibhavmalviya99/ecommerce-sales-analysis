-- Records every check, then stops the session when one does not match this dataset.
-- Re-running replaces the log. 05_analysis.sql refuses to run against a failed log.
SET search_path TO olist, public;

TRUNCATE data_quality_log;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'customers', COUNT(*), 99441, COUNT(*) = 99441,
       'Kaggle customers file.'
FROM customers;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'orders', COUNT(*), 99441, COUNT(*) = 99441,
       'Kaggle orders file. One customer_id per order.'
FROM orders;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'order_items', COUNT(*), 112650, COUNT(*) = 112650,
       'Kaggle order items file.'
FROM order_items;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'order_payments', COUNT(*), 103886, COUNT(*) = 103886,
       'Kaggle payments file. An order can have several rows.'
FROM order_payments;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'order_reviews', COUNT(*), 99224, COUNT(*) = 99224,
       'Kaggle reviews file. review_id is not a key; review_key is.'
FROM order_reviews;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'products', COUNT(*), 32951, COUNT(*) = 32951,
       'Kaggle products file.'
FROM products;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'sellers', COUNT(*), 3095, COUNT(*) = 3095,
       'Kaggle sellers file.'
FROM sellers;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'geolocation', COUNT(*), 1000163, COUNT(*) = 1000163,
       'Kaggle geolocation file. Many points share one zip prefix.'
FROM geolocation;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'product_category_translation', COUNT(*), 71, COUNT(*) = 71,
       'English names for product categories.'
FROM product_category_translation;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'delivered_missing_delivery_timestamp', COUNT(*), 8, COUNT(*) = 8,
       'Left out of delivery-time and late-delivery measures.'
FROM orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NULL;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'delivery_before_purchase', COUNT(*), 0, COUNT(*) = 0,
       'A delivery timestamp before purchase would be dropped from the time split.'
FROM orders
WHERE order_delivered_customer_date < order_purchase_timestamp;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'duplicate_review_ids', COUNT(*), 789, COUNT(*) = 789,
       'Why order_reviews uses the review_key surrogate.'
FROM (SELECT review_id FROM order_reviews GROUP BY 1 HAVING COUNT(*) > 1) d;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'orders_with_multiple_reviews', COUNT(*), 547, COUNT(*) = 547,
       'Score questions use the latest review on the order, not the average.'
FROM (SELECT order_id FROM order_reviews GROUP BY 1 HAVING COUNT(*) > 1) d;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'products_without_category', COUNT(*), 610, COUNT(*) = 610,
       'Labeled unknown. English name, else Portuguese name, else unknown.'
FROM products
WHERE product_category_name IS NULL;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'products_without_english_translation', COUNT(*), 13, COUNT(*) = 13,
       'Kept under the Portuguese category name. Two names have no translation: pc_gamer and portateis_cozinha_e_preparadores_de_alimentos.'
FROM products p
WHERE p.product_category_name IS NOT NULL
  AND NOT EXISTS (
      SELECT 1 FROM product_category_translation t
      WHERE t.product_category_name = p.product_category_name
  );

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'payment_vs_items_mismatch_over_1_brl', COUNT(*), 249, COUNT(*) = 249,
       'Item price plus freight versus payment total, gap above 1 BRL. Product revenue uses item price, not payments.'
FROM (
    SELECT i.order_id
    FROM (SELECT order_id, SUM(price + freight_value) AS items_total FROM order_items GROUP BY 1) i
    JOIN (SELECT order_id, SUM(payment_value) AS paid FROM order_payments GROUP BY 1) p USING (order_id)
    WHERE ABS(i.items_total - p.paid) > 1
) d;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'orders_without_items', COUNT(*), 775, COUNT(*) = 775,
       'None of these are delivered. Unavailable and canceled orders make up almost all of them.'
FROM orders o
WHERE NOT EXISTS (SELECT 1 FROM order_items oi WHERE oi.order_id = o.order_id);

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'delivered_orders_without_items', COUNT(*), 0, COUNT(*) = 0,
       'Product revenue inner-joins items. A delivered order with no items would disappear from that total.'
FROM orders o
WHERE o.order_status = 'delivered'
  AND NOT EXISTS (SELECT 1 FROM order_items oi WHERE oi.order_id = o.order_id);

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'delivered_orders_without_payment', COUNT(*), 1, COUNT(*) = 1,
       'Included in product revenue. Absent from the payment mix.'
FROM orders o
WHERE o.order_status = 'delivered'
  AND NOT EXISTS (SELECT 1 FROM order_payments p WHERE p.order_id = o.order_id);

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'review_score_out_of_range', COUNT(*), 0, COUNT(*) = 0,
       'Scores must be 1 to 5. The column check enforces the same rule on load.'
FROM order_reviews
WHERE review_score IS NOT NULL
  AND review_score NOT BETWEEN 1 AND 5;

INSERT INTO data_quality_log (check_name, observed, expected, passed, note)
SELECT 'geolocation_points_outside_brazil', COUNT(*), 42, COUNT(*) = 42,
       'Left out of the zip-prefix coordinate average. Bounds: latitude -34 to 6, longitude -74 to -34.'
FROM geolocation
WHERE geolocation_lat NOT BETWEEN -34 AND 6
   OR geolocation_lng NOT BETWEEN -74 AND -34;

SELECT passed, check_name, observed, expected, note
FROM data_quality_log
ORDER BY passed, check_name;

DO $$
DECLARE
    detail text;
BEGIN
    SELECT string_agg(
               format('%s observed %s expected %s', check_name, observed, expected),
               '; ' ORDER BY check_name)
    INTO detail
    FROM data_quality_log
    WHERE NOT passed;

    IF detail IS NOT NULL THEN
        RAISE EXCEPTION 'Data-quality checks failed: %', detail;
    END IF;
END $$;
