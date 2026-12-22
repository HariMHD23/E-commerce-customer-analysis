-- =====================================================================
-- E-commerce customer analysis (PostgreSQL)
-- Run from the project folder:  psql -d <your_db> -f ecommerce_analysis.sql
-- Data: data/customers.csv (150 rows), data/orders.csv (600 rows). Currency: INR.
-- Realized revenue = Completed orders only: SUM(quantity * unitprice).
-- =====================================================================

-- ---------- STEP 1: CREATE TABLES ----------
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customerid  INTEGER PRIMARY KEY,
    city        TEXT,
    segment     TEXT
);

CREATE TABLE orders (
    orderid     INTEGER PRIMARY KEY,
    customerid  INTEGER,
    orderdate   DATE,
    category    TEXT,
    quantity    INTEGER,
    unitprice   NUMERIC(12,2),
    status      TEXT
);
-- No foreign key on purpose: we check unmatched IDs ourselves in Q04.
-- (Adding it after the check passes is good practice:
--  ALTER TABLE orders ADD FOREIGN KEY (customerid) REFERENCES customers(customerid);)

-- ---------- STEP 2: IMPORT CSVs (client-side, headers skipped) ----------
\copy customers FROM 'data/customers.csv' WITH (FORMAT csv, HEADER true)
\copy orders    FROM 'data/orders.csv'    WITH (FORMAT csv, HEADER true)

-- ---------- STEP 3: QUERIES ----------

-- Q01 | Row counts after import
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers
UNION ALL
SELECT 'orders', COUNT(*) FROM orders;

-- Q02 | Unique IDs: total rows vs distinct IDs (the two must match)
SELECT 'customers.customerid' AS id_column, COUNT(*) AS total_rows, COUNT(DISTINCT customerid) AS distinct_ids,
       COUNT(*) - COUNT(DISTINCT customerid) AS duplicates
FROM customers
UNION ALL
SELECT 'orders.orderid', COUNT(*), COUNT(DISTINCT orderid), COUNT(*) - COUNT(DISTINCT orderid)
FROM orders;

-- Q03 | Missing values per column (COUNT(*) - COUNT(col) counts NULLs)
SELECT COUNT(*) - COUNT(customerid) AS cust_id_nulls,
       COUNT(*) - COUNT(city)       AS city_nulls,
       COUNT(*) - COUNT(segment)    AS segment_nulls,
       (SELECT COUNT(*) - COUNT(customerid) FROM orders) AS ord_customerid_nulls,
       (SELECT COUNT(*) - COUNT(orderdate)  FROM orders) AS orderdate_nulls,
       (SELECT COUNT(*) - COUNT(category)   FROM orders) AS category_nulls,
       (SELECT COUNT(*) - COUNT(quantity)   FROM orders) AS quantity_nulls,
       (SELECT COUNT(*) - COUNT(unitprice)  FROM orders) AS unitprice_nulls,
       (SELECT COUNT(*) - COUNT(status)     FROM orders) AS status_nulls
FROM customers;

-- Q04 | Unmatched customer IDs: orders whose customer does not exist (LEFT JOIN + IS NULL)
SELECT COUNT(*) AS orders_without_customer
FROM orders o
LEFT JOIN customers c ON c.customerid = o.customerid
WHERE c.customerid IS NULL;

-- Q05 | Customers who never ordered (LEFT JOIN from customers)
SELECT c.customerid, c.city, c.segment
FROM customers c
LEFT JOIN orders o ON o.customerid = c.customerid
WHERE o.orderid IS NULL
ORDER BY c.customerid;

-- Q06 | Order status mix and share of orders returned
SELECT status,
       COUNT(*) AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_all_orders
FROM orders
GROUP BY status
ORDER BY orders DESC;

-- Q07 | Monthly completed revenue
SELECT TO_CHAR(DATE_TRUNC('month', orderdate), 'YYYY-MM') AS month,
       COUNT(*) AS completed_orders,
       SUM(quantity * unitprice) AS revenue
FROM orders
WHERE status = 'Completed'
GROUP BY DATE_TRUNC('month', orderdate)
ORDER BY month;

-- Q08 | City performance (completed orders only)
SELECT c.city,
       COUNT(DISTINCT c.customerid) AS buying_customers,
       COUNT(*) AS completed_orders,
       SUM(o.quantity * o.unitprice) AS revenue,
       ROUND(SUM(o.quantity * o.unitprice) / COUNT(*), 2) AS avg_order_value
FROM customers c
JOIN orders o ON o.customerid = c.customerid
WHERE o.status = 'Completed'
GROUP BY c.city
ORDER BY revenue DESC;

-- Q09 | Average completed order value by month (highest month first)
SELECT TO_CHAR(DATE_TRUNC('month', orderdate), 'YYYY-MM') AS month,
       ROUND(AVG(quantity * unitprice), 2) AS avg_order_value,
       COUNT(*) AS completed_orders
FROM orders
WHERE status = 'Completed'
GROUP BY DATE_TRUNC('month', orderdate)
ORDER BY avg_order_value DESC;

-- Q10 | Customers with at least TWO completed orders (WHERE filters rows, HAVING filters groups)
SELECT customerid,
       COUNT(*) AS completed_orders,
       SUM(quantity * unitprice) AS revenue
FROM orders
WHERE status = 'Completed'
GROUP BY customerid
HAVING COUNT(*) >= 2
ORDER BY completed_orders DESC, revenue DESC, customerid;

-- Q11 | Repeat-buyer rate: customers with 1 vs 2+ completed orders
WITH cust_orders AS (
    SELECT customerid, COUNT(*) AS n
    FROM orders
    WHERE status = 'Completed'
    GROUP BY customerid
)
SELECT COUNT(*)                                   AS customers_with_completed_orders,
       COUNT(*) FILTER (WHERE n = 1)              AS one_time_buyers,
       COUNT(*) FILTER (WHERE n >= 2)             AS repeat_buyers,
       ROUND(100.0 * COUNT(*) FILTER (WHERE n >= 2) / COUNT(*), 1) AS repeat_buyer_pct
FROM cust_orders;

-- Q12 | TOP 10 customers by completed revenue (the brief's query, as given)
SELECT c.customerid, c.city,
       SUM(o.quantity * o.unitprice) AS revenue
FROM customers c JOIN orders o
ON c.customerid = o.customerid
WHERE o.status = 'Completed'
GROUP BY c.customerid, c.city
ORDER BY revenue DESC LIMIT 10;

-- Q13 | TOP 10 customers using a CTE + RANK (handles ties, adds share of revenue)
WITH customer_revenue AS (
    SELECT c.customerid, c.city, c.segment,
           COUNT(*) AS completed_orders,
           SUM(o.quantity * o.unitprice) AS revenue
    FROM customers c
    JOIN orders o ON o.customerid = c.customerid
    WHERE o.status = 'Completed'
    GROUP BY c.customerid, c.city, c.segment
),
ranked AS (
    SELECT *,
           RANK() OVER (ORDER BY revenue DESC) AS revenue_rank,
           ROUND(100.0 * revenue / SUM(revenue) OVER (), 2) AS pct_of_total_revenue
    FROM customer_revenue
)
SELECT revenue_rank, customerid, city, segment, completed_orders, revenue, pct_of_total_revenue
FROM ranked
WHERE revenue_rank <= 10
ORDER BY revenue_rank, customerid;

-- Q14 | Category and segment view (completed revenue)
SELECT o.category,
       c.segment,
       COUNT(*) AS completed_orders,
       SUM(o.quantity * o.unitprice) AS revenue
FROM orders o
JOIN customers c ON c.customerid = o.customerid
WHERE o.status = 'Completed'
GROUP BY o.category, c.segment
ORDER BY o.category, revenue DESC;

-- Q15 | Double-counting after a join: WRONG vs RIGHT
-- A customer with 5 orders appears on 5 joined rows, so COUNT(*) counts customers 5 times.
SELECT c.city,
       COUNT(c.customerid)           AS wrong_customer_count,   -- counts joined rows
       COUNT(DISTINCT c.customerid)  AS right_customer_count    -- counts each customer once
FROM customers c
JOIN orders o ON o.customerid = c.customerid
GROUP BY c.city
ORDER BY c.city;

-- Q16 | Return rate by category (share of ALL orders in the category that were returned)
SELECT category,
       COUNT(*) AS orders,
       COUNT(*) FILTER (WHERE status = 'Returned') AS returned_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'Returned') / COUNT(*), 2) AS return_rate_pct,
       SUM(quantity * unitprice) FILTER (WHERE status = 'Returned') AS returned_value
FROM orders
GROUP BY category
ORDER BY return_rate_pct DESC;

-- Q17 | Return rate by city
SELECT c.city,
       COUNT(*) AS orders,
       COUNT(*) FILTER (WHERE o.status = 'Returned') AS returned_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE o.status = 'Returned') / COUNT(*), 2) AS return_rate_pct
FROM orders o
JOIN customers c ON c.customerid = o.customerid
GROUP BY c.city
ORDER BY return_rate_pct DESC;
