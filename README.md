# Ecommerce Sales Analysis

PostgreSQL analysis of e-commerce sales, based on the Olist Brazilian e-commerce public dataset (about 100,000 orders, 2016-2018).
The database is rebuilt from the CSVs with `./run.sh`. Data-quality checks are stored and
block the analysis when they fail. Query output from the last run is in `results/`.

## Definitions

These definitions are the same in every query.

- **Product revenue** is the sum of item price on orders with status `delivered`. Freight is a separate column. It is not inside product revenue.
- **A customer** is `customer_unique_id`. `customer_id` is one row per order.
- **Late** means the delivery calendar date is after the estimated calendar date. The estimate is stored at midnight, so a timestamp comparison treats a same-day delivery as late. That comparison is not used.
- **Category** is the English name, otherwise the Portuguese name, otherwise `unknown`.
- **Trend window** is purchase months from January 2017 through August 2018. 2016 and September-October 2018 are incomplete and are left out of trends.
- **Distance** is kilometres between the average in-Brazil coordinate of the seller zip and the customer zip. An order's distance band uses its farthest item. Bands are 0-99, 100-499, 500-999, and 1000+ km.
- **Review score** on an order is the latest review, not the average of several reviews.
- Payments are never joined to items at line level. Each side is aggregated first.

## What the queries answer

1. How do product revenue, freight, order value, and basket size move month to month, and what does the same month last year look like?
2. Which categories and products produce the revenue?
3. Which states produce the revenue, and where is freight heaviest?
4. How do delivered orders get paid?
5. Where do deliveries run late, and how is the time split between approval, the seller, and the carrier?
6. Do late deliveries score worse, including inside the same state and the same distance band?
7. How concentrated is revenue among sellers?
8. How many customers come back, in a later month and at all?
9. Which customer groups hold the revenue?
10. Where do canceled and unavailable orders sit?
11. How do freight, delivery days, and lateness change with distance?

## Key findings

Numbers below are from `results/analysis.txt`.

- Growth is more orders, not bigger baskets. Items per order stay between 1.11 and 1.22. Average product-revenue per order stays between R$ 124 and R$ 149 in the trend window (`Q1`). November 2017 is the spike: product revenue R$ 987,765, up 52.4% from October, then December falls 26.5% from that spike. Year over year is the useful comparison after that. January 2018 is up 727% on a January 2017 base of 750 orders. By August 2018 the gain is 51.2% (R$ 838,577 versus R$ 554,700).
- Health and beauty is the largest category at 9.3% of delivered product revenue (R$ 1.23 million), then watches and gifts at 8.8% and bed, bath and table at 7.7% (`Q2`). Watches carry less freight (R$ 98,156 on R$ 1.17 million) than bed, bath and table (R$ 201,775 on R$ 1.02 million).
- São Paulo is 38.3% of delivered product revenue (R$ 5.07 million) and one of the fastest large states: 8.7 calendar days, 4.5% late (`Q4`, `Q6`). Freight there is 13.9% of product revenue. In Maranhão it is 26.3%, and Alagoas is late 21.4% of the time at 24.5 days.
- The clock is mostly after the carrier has the parcel. On 95,082 delivered orders with ordered timestamps, purchase to approval averages 0.40 days, approval to carrier 2.85 days, and carrier to customer 9.36 days (`Q6b`). Another 1,373 orders have an out-of-order timestamp and are excluded from those averages. Sellers miss the shipping limit on 9.3% of delivered items (10,270 of 110,195) (`Q6c`). Approval speed is not the problem.
- Distance tracks both cost and lateness (`Q13`). Under 100 km, average freight is R$ 11.76 (11.8% of item price), delivery takes 6.4 days, and 4.5% are late. Beyond 1,000 km those figures are R$ 31.66 (20.6%), 19.0 days, and 10.4% late. 109,660 of 110,197 delivered items have a usable coordinate.
- Late orders score worse, and the gap is not just long-haul orders mixed in. Among reviewed delivered orders, 6,381 are late and average 2.27, against 4.29 for 89,443 on-time orders (`Q7`). Inside São Paulo the gap is still 1.78 points (1,786 late orders). Inside Rio de Janeiro it is 2.33 (1,456 late orders). Inside every distance band it stays between 1.60 and 2.08 (`Q7b`, `Q7d`). This is an association. It does not by itself say that moving a delivery up would raise the score by two points. Score 1 reviews include a comment 76.5% of the time; score 5 reviews, 35.8% (`Q7c`).
- 533 sellers, 17.9% of the 2,970 sellers with a delivered sale, produce 80% of delivered product revenue (`Q8`). The seller file has 3,095 sellers; the rest have no delivered items.
- Repeat purchase is a thin slice of the business. 2,801 customers (3.0%) have two or more delivered orders and account for 5.5% of product revenue (`Q9`). In every 2017 cohort, under 1% buy again in any single later month. By month 6, the share who have bought at least once more is between 1.41% (February) and 2.29% (August) (`Q10`).
- The group worth a retention offer is not the loyal handful. Loyal customers (two or more orders, and a recent score of 3 or 4) are 1.7% of customers and 3.1% of product revenue (`Q11`). At-risk high-value customers are 12.2% of customers and 20.7% of product revenue, with an average of 452 days since the last delivered order and R$ 240 average spend. Recent big spenders are 5.8% of customers, 14.8% of product revenue, 58 days since the last order, and R$ 362 average spend. Lost low-value customers are 12.7% of people and only 4.2% of revenue.
- Cancellations are not a category failure. There are 625 canceled orders (164 with no items) and 609 unavailable orders (603 with no items) (`Q12`). Large states sit near 1% to 1.5% not fulfilled. Unavailable orders usually have no line, so they cannot be blamed on a category.
- Credit cards are 78.5% of delivered payment value, with 3.5 installments on average across payment rows. Boleto is 18.0% (`Q5`). 2,182 delivered orders use more than one method, so the order counts overlap. Payment value includes freight and is not product revenue. 249 orders differ from item price plus freight by more than R$ 1 (`results/data_quality.txt`).

## Setup

The nine Kaggle CSVs live in `data/` and are not committed. Download "Brazilian E-Commerce Public Dataset by Olist" and keep the original file names.

From this folder, with PostgreSQL running and `psql` on your path:

```bash
./run.sh
```

The script creates `olist_sales` with UTF-8 if needed, then runs the SQL in order and stops on the first error. It writes `results/load_counts.txt`, `results/data_quality.txt`, and `results/analysis.txt`.

`psql` from Postgres.app is `/Applications/Postgres.app/Contents/Versions/latest/bin/psql`.

Docker, if port 5432 is free:

```bash
docker compose up -d
PGPASSWORD=postgres PSQL="psql -h localhost -U postgres" ./run.sh
```

pgAdmin cannot run `\copy`. Run `01_schema.sql`, import each CSV into the matching table (header on, comma separated, columns in file order), and for `order_reviews` map the seven CSV columns and leave `review_key` out. Then run `02_indexes.sql`, `03_data_quality.sql`, `04_views.sql`, and `05_analysis.sql`. Do not run `02_load.sql` in pgAdmin: it truncates the tables.

Running `./run.sh` again rebuilds the schema from the CSVs.

## Files

| File | Purpose |
|---|---|
| `01_schema.sql` | Tables, keys, checks, the data-quality log |
| `02_load.sql` | Truncate and reload the CSVs. Safe to repeat. |
| `02_indexes.sql` | Indexes and `ANALYZE`. Safe to repeat. |
| `03_data_quality.sql` | Writes `data_quality_log` and stops when a check does not match this dataset |
| `04_views.sql` | Category names, order revenue, zip coordinates, distance |
| `05_analysis.sql` | The questions above. Stops if the quality log failed or is empty. |
| `run.sh` | Full rebuild |
| `results/` | Output of the last `./run.sh` |

## Decisions that change the numbers

- Eight delivered orders have no delivery timestamp. They are out of every late-delivery and delivery-day figure.
- Forty-two geolocation points fall outside Brazil (latitude -34 to 6, longitude -74 to -34). They are left out of the zip average. 537 delivered items then have no distance.
- Two category names have no English translation (`pc_gamer` and `portateis_cozinha_e_preparadores_de_alimentos`, 13 products). They stay under the Portuguese name. 610 products have no category and are `unknown`.
- 789 `review_id` values repeat, and 547 orders have more than one review. The score used later is the latest review on that order.
- One delivered order has no payment row. It stays in product revenue and is absent from the payment mix.
- Zip prefixes are `TEXT` so leading zeros stay. State codes are `TEXT` so they are not padded.
- The products CSV headers spell two columns `lenght`. `\copy` loads by position, which matches the table.
- The translation CSV has a UTF-8 BOM on its header line. `\copy` skips that line.
- RFM recency and monetary use quartile cut points, so customers who tie stay in the same score. Frequency is a flag for two or more orders, because a four-bin score would put almost everyone in one bin. The reference date is the latest delivered purchase.
- Cohort month 0 is the month of the first delivered order. `pct_bought_in_month` is purchases in that month only. `pct_bought_again_by_month` is anyone who purchased in month 1 through N.
