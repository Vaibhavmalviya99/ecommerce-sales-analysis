-- Load the Kaggle CSVs. Run from the project folder, with the server set to stop on error:
--   psql -d olist_sales -v ON_ERROR_STOP=1 -f 02_load.sql
-- \copy maps columns by position, not by the header names, and each \copy stays on one line.
-- The products file spells two headers "lenght"; the table columns are "length". Position still matches.
-- product_category_name_translation.csv has a UTF-8 BOM on the header line. \copy skips that line.
\set ON_ERROR_STOP on
SET search_path TO olist, public;

BEGIN;

TRUNCATE
    data_quality_log,
    order_reviews,
    order_payments,
    order_items,
    orders,
    products,
    customers,
    sellers,
    geolocation,
    product_category_translation
RESTART IDENTITY;

\copy product_category_translation FROM 'data/product_category_name_translation.csv' WITH (FORMAT csv, HEADER true)
\copy customers FROM 'data/olist_customers_dataset.csv' WITH (FORMAT csv, HEADER true)
\copy sellers FROM 'data/olist_sellers_dataset.csv' WITH (FORMAT csv, HEADER true)
\copy products FROM 'data/olist_products_dataset.csv' WITH (FORMAT csv, HEADER true)
\copy geolocation FROM 'data/olist_geolocation_dataset.csv' WITH (FORMAT csv, HEADER true)
\copy orders FROM 'data/olist_orders_dataset.csv' WITH (FORMAT csv, HEADER true)
\copy order_items FROM 'data/olist_order_items_dataset.csv' WITH (FORMAT csv, HEADER true)
\copy order_payments FROM 'data/olist_order_payments_dataset.csv' WITH (FORMAT csv, HEADER true)
\copy order_reviews (review_id, order_id, review_score, review_comment_title, review_comment_message, review_creation_date, review_answer_timestamp) FROM 'data/olist_order_reviews_dataset.csv' WITH (FORMAT csv, HEADER true)

COMMIT;

SELECT 'customers' AS tbl, COUNT(*) FROM customers
UNION ALL SELECT 'orders', COUNT(*) FROM orders
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL SELECT 'order_payments', COUNT(*) FROM order_payments
UNION ALL SELECT 'order_reviews', COUNT(*) FROM order_reviews
UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'sellers', COUNT(*) FROM sellers
UNION ALL SELECT 'geolocation', COUNT(*) FROM geolocation
UNION ALL SELECT 'product_category_translation', COUNT(*) FROM product_category_translation
ORDER BY 1;
