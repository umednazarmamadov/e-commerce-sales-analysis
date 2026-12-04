-- Сверяю расчёты в Pandas по базе data/processed/retail.sqlite.
-- Храню суммы в тысячных долях фунта (_mgbp), чтобы сохранить точность исходных цен.
-- name: kpi
SELECT
    SUM(CASE WHEN kind = 'sale' THEN amount_mgbp ELSE 0 END) AS gross_mgbp,
    -SUM(CASE WHEN kind = 'credit' THEN amount_mgbp ELSE 0 END) AS credit_mgbp,
    SUM(amount_mgbp) AS net_mgbp,
    COUNT(DISTINCT CASE WHEN kind = 'sale' THEN invoice_no END) AS orders,
    COUNT(DISTINCT CASE WHEN kind = 'sale' THEN customer_id END) AS buyers,
    SUM(CASE WHEN kind = 'sale' THEN quantity ELSE 0 END) AS sold_units,
    -SUM(CASE WHEN kind = 'credit' THEN quantity ELSE 0 END) AS credited_units,
    COUNT(DISTINCT CASE WHEN kind = 'credit' THEN invoice_no END) AS credit_notes
FROM transactions;

-- name: monthly
WITH by_month AS (
    SELECT substr(invoice_date, 1, 7) AS month,
           SUM(CASE WHEN kind = 'sale' THEN amount_mgbp ELSE 0 END) AS gross_mgbp,
           SUM(amount_mgbp) AS net_mgbp
    FROM transactions
    GROUP BY month
),
previous AS (
    SELECT *, LAG(net_mgbp) OVER (ORDER BY month) AS prev_net
    FROM by_month
)
SELECT month, gross_mgbp, net_mgbp,
       CASE WHEN month < (SELECT substr(MAX(invoice_date), 1, 7) FROM transactions)
            THEN ROUND(100.0 * (net_mgbp - prev_net) / NULLIF(prev_net, 0), 2)
       END AS mom_net_pct
FROM previous
ORDER BY month;

-- name: top_value
-- Сначала суммирую продажи по артикулу, затем добавляю его название из справочника.
WITH totals AS (
    SELECT stock_code, SUM(amount_mgbp) AS gross_mgbp
    FROM transactions
    WHERE kind = 'sale'
    GROUP BY stock_code
)
SELECT t.stock_code, p.description, t.gross_mgbp
FROM totals AS t
JOIN products AS p ON p.stock_code = t.stock_code
ORDER BY t.gross_mgbp DESC, t.stock_code
LIMIT 10;

-- name: top_units
SELECT stock_code, SUM(quantity) AS sold_units
FROM transactions
WHERE kind = 'sale'
GROUP BY stock_code
ORDER BY sold_units DESC, stock_code
LIMIT 10;

-- name: countries
SELECT country, SUM(amount_mgbp) AS net_mgbp,
       COUNT(DISTINCT CASE WHEN kind = 'sale' THEN invoice_no END) AS orders
FROM transactions
GROUP BY country
ORDER BY net_mgbp DESC, country;

-- name: customers
-- Оставляю клиентов хотя бы с одной покупкой. Их возвраты тоже учитываю в чистой выручке.
SELECT customer_id, SUM(amount_mgbp) AS net_mgbp,
       COUNT(DISTINCT CASE WHEN kind = 'sale' THEN invoice_no END) AS orders
FROM transactions
WHERE customer_id IS NOT NULL
GROUP BY customer_id
HAVING COUNT(DISTINCT CASE WHEN kind = 'sale' THEN invoice_no END) > 0
ORDER BY net_mgbp DESC, customer_id
LIMIT 10;

-- name: repeat_buyers
WITH frequency AS (
    SELECT customer_id, COUNT(DISTINCT invoice_no) AS orders
    FROM transactions
    WHERE kind = 'sale' AND customer_id IS NOT NULL
    GROUP BY customer_id
)
SELECT COUNT(*) AS buyers, SUM(CASE WHEN orders >= 2 THEN 1 ELSE 0 END) AS repeat_buyers,
       ROUND(100.0 * SUM(CASE WHEN orders >= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS repeat_pct
FROM frequency;
