-- Shared definitions for the analysis.
-- Product revenue is item price. Freight stays in its own column.
-- Late means the delivery calendar date is after the estimated calendar date.
-- The estimated timestamp is midnight, so comparing raw timestamps marks same-day deliveries late.
SET search_path TO olist, public;

DROP VIEW IF EXISTS vw_order_distance;
DROP VIEW IF EXISTS vw_item_distance;
DROP VIEW IF EXISTS vw_order_revenue;
DROP VIEW IF EXISTS vw_geo_zip;
DROP VIEW IF EXISTS vw_product;

CREATE VIEW vw_product AS
SELECT p.product_id,
       COALESCE(t.product_category_name_english, p.product_category_name, 'unknown') AS category
FROM products p
LEFT JOIN product_category_translation t
       ON t.product_category_name = p.product_category_name;

-- One coordinate per zip prefix. Points outside Brazil are excluded before the average.
CREATE VIEW vw_geo_zip AS
SELECT geolocation_zip_code_prefix AS zip_prefix,
       AVG(geolocation_lat) AS lat,
       AVG(geolocation_lng) AS lng,
       COUNT(*) AS points
FROM geolocation
WHERE geolocation_lat BETWEEN -34 AND 6
  AND geolocation_lng BETWEEN -74 AND -34
GROUP BY 1;

-- One row per order that has items. Orders and payments are never joined at line level.
CREATE VIEW vw_order_revenue AS
SELECT o.order_id,
       o.customer_id,
       c.customer_unique_id,
       c.customer_state,
       c.customer_zip_code_prefix,
       o.order_status,
       o.order_purchase_timestamp,
       o.order_approved_at,
       o.order_delivered_carrier_date,
       o.order_delivered_customer_date,
       o.order_estimated_delivery_date,
       COUNT(*) AS items,
       SUM(oi.price) AS items_revenue,
       SUM(oi.freight_value) AS freight,
       (o.order_delivered_customer_date::date - o.order_purchase_timestamp::date) AS delivery_days,
       (o.order_delivered_customer_date::date > o.order_estimated_delivery_date::date) AS is_late
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
JOIN order_items oi ON oi.order_id = o.order_id
GROUP BY o.order_id, o.customer_id, c.customer_unique_id, c.customer_state,
         c.customer_zip_code_prefix, o.order_status, o.order_purchase_timestamp,
         o.order_approved_at, o.order_delivered_carrier_date,
         o.order_delivered_customer_date, o.order_estimated_delivery_date;

-- Seller-to-customer distance in kilometres. Items whose zip has no in-Brazil point are absent.
CREATE VIEW vw_item_distance AS
SELECT oi.order_id,
       oi.order_item_id,
       oi.price,
       oi.freight_value,
       oi.shipping_limit_date,
       o.order_status,
       s.seller_state,
       c.customer_state,
       (2 * 6371 * asin(least(1.0, sqrt(
           power(sin(radians(dest.lat - origin.lat) / 2), 2)
           + cos(radians(origin.lat)) * cos(radians(dest.lat))
             * power(sin(radians(dest.lng - origin.lng) / 2), 2)
       )))) AS distance_km
FROM order_items oi
JOIN orders o ON o.order_id = oi.order_id
JOIN customers c ON c.customer_id = o.customer_id
JOIN sellers s ON s.seller_id = oi.seller_id
JOIN vw_geo_zip origin ON origin.zip_prefix = s.seller_zip_code_prefix
JOIN vw_geo_zip dest ON dest.zip_prefix = c.customer_zip_code_prefix;

-- Farthest item on the order. Delivery days belong to the order, not to each item.
CREATE VIEW vw_order_distance AS
SELECT order_id,
       MAX(distance_km) AS distance_km,
       CASE
           WHEN MAX(distance_km) < 100 THEN '0-99 km'
           WHEN MAX(distance_km) < 500 THEN '100-499 km'
           WHEN MAX(distance_km) < 1000 THEN '500-999 km'
           ELSE '1000+ km'
       END AS distance_band,
       CASE
           WHEN MAX(distance_km) < 100 THEN 1
           WHEN MAX(distance_km) < 500 THEN 2
           WHEN MAX(distance_km) < 1000 THEN 3
           ELSE 4
       END AS band_order
FROM vw_item_distance
GROUP BY order_id;
