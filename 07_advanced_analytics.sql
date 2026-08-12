-- ============================================================
-- Advanced Analytics & Statistical SQL
-- Author: Nisha Bharadwaj | Senior Technical Business Analyst
-- Use Case: Forecasting, segmentation, predictive indicators
-- Compatible: Snowflake, PostgreSQL, SQL Server, BigQuery
-- ============================================================


-- -------------------------------------------------------
-- 1. SIMPLE LINEAR REGRESSION in SQL
--    Business use: Revenue forecasting, trend prediction
-- -------------------------------------------------------
WITH regression_data AS (
    SELECT
        ROW_NUMBER() OVER (ORDER BY sale_month) AS x,
        sale_month,
        monthly_revenue AS y,
        COUNT(*) OVER () AS n,
        SUM(ROW_NUMBER() OVER (ORDER BY sale_month)) OVER () AS sum_x,
        SUM(monthly_revenue) OVER () AS sum_y,
        SUM(ROW_NUMBER() OVER (ORDER BY sale_month) * monthly_revenue) OVER () AS sum_xy,
        SUM(POWER(ROW_NUMBER() OVER (ORDER BY sale_month), 2)) OVER () AS sum_x2
    FROM monthly_sales
),
regression_coefficients AS (
    SELECT
        (n * sum_xy - sum_x * sum_y) / NULLIF(n * sum_x2 - POWER(sum_x, 2), 0) AS slope,
        (sum_y - ((n * sum_xy - sum_x * sum_y) / NULLIF(n * sum_x2 - POWER(sum_x, 2), 0)) * sum_x) / n AS intercept,
        n,
        slope * x + intercept AS predicted_value
    FROM regression_data
    LIMIT 1
)
SELECT
    rd.sale_month,
    rd.y AS actual_revenue,
    ROUND(rc.slope * rd.x + rc.intercept, 2) AS predicted_revenue,
    ROUND(rd.y - (rc.slope * rd.x + rc.intercept), 2) AS residual
FROM regression_data rd
CROSS JOIN regression_coefficients rc
ORDER BY rd.sale_month;


-- -------------------------------------------------------
-- 2. RFM SEGMENTATION — Recency, Frequency, Monetary
--    Business use: Customer segmentation, marketing targeting
-- -------------------------------------------------------
WITH rfm_base AS (
    SELECT
        customer_id,
        DATEDIFF('day', MAX(order_date), CURRENT_DATE) AS recency_days,
        COUNT(DISTINCT order_id) AS frequency,
        SUM(order_amount) AS monetary_value
    FROM orders
    WHERE order_status = 'COMPLETED'
    GROUP BY customer_id
),
rfm_scores AS (
    SELECT
        customer_id,
        recency_days,
        frequency,
        monetary_value,
        NTILE(5) OVER (ORDER BY recency_days ASC) AS r_score,
        NTILE(5) OVER (ORDER BY frequency DESC) AS f_score,
        NTILE(5) OVER (ORDER BY monetary_value DESC) AS m_score
    FROM rfm_base
)
SELECT
    customer_id,
    recency_days,
    frequency,
    ROUND(monetary_value, 2) AS monetary_value,
    r_score,
    f_score,
    m_score,
    (r_score + f_score + m_score) AS rfm_total_score,
    CASE
        WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
        WHEN r_score >= 3 AND f_score >= 3 THEN 'Loyal Customers'
        WHEN r_score >= 4 AND f_score <= 2 THEN 'Recent Customers'
        WHEN r_score <= 2 AND f_score >= 4 AND m_score >= 4 THEN 'At Risk Champions'
        WHEN r_score <= 2 AND f_score <= 2 THEN 'Lost Customers'
        ELSE 'Potential Loyalists'
    END AS customer_segment
FROM rfm_scores
ORDER BY rfm_total_score DESC;


-- -------------------------------------------------------
-- 3. MOVING AVERAGE FORECASTING
--    Business use: Demand planning, capacity forecasting
-- -------------------------------------------------------
WITH historical_data AS (
    SELECT
        period_date,
        actual_value,
        AVG(actual_value) OVER (
            ORDER BY period_date
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) AS ma_3period,
        AVG(actual_value) OVER (
            ORDER BY period_date
            ROWS BETWEEN 5 PRECEDING AND CURRENT ROW
        ) AS ma_6period,
        -- Exponential smoothing (alpha = 0.3)
        actual_value * 0.3 + LAG(actual_value, 1) OVER (ORDER BY period_date) * 0.7 AS exp_smoothed
    FROM time_series_data
)
SELECT
    period_date,
    actual_value,
    ROUND(ma_3period, 2) AS forecast_3period_ma,
    ROUND(ma_6period, 2) AS forecast_6period_ma,
    ROUND(exp_smoothed, 2) AS forecast_exponential,
    -- Forecast accuracy
    ROUND(ABS(actual_value - ma_3period) / NULLIF(actual_value, 0) * 100, 2) AS mape_3period,
    ROUND(ABS(actual_value - ma_6period) / NULLIF(actual_value, 0) * 100, 2) AS mape_6period
FROM historical_data
ORDER BY period_date;


-- -------------------------------------------------------
-- 4. GEOGRAPHIC PERFORMANCE ANALYSIS
--    Business use: Regional sales reporting, territory planning
-- -------------------------------------------------------
WITH regional_metrics AS (
    SELECT
        region,
        country,
        city,
        SUM(revenue) AS total_revenue,
        COUNT(DISTINCT customer_id) AS unique_customers,
        COUNT(DISTINCT order_id) AS total_orders,
        AVG(order_value) AS avg_order_value,
        SUM(revenue) / NULLIF(COUNT(DISTINCT customer_id), 0) AS revenue_per_customer
    FROM sales_transactions
    WHERE sale_date >= DATEADD('year', -1, CURRENT_DATE)
    GROUP BY region, country, city
)
SELECT
    region,
    country,
    city,
    total_revenue,
    unique_customers,
    total_orders,
    ROUND(avg_order_value, 2) AS avg_order_value,
    ROUND(revenue_per_customer, 2) AS revenue_per_customer,
    -- Regional contribution
    ROUND(total_revenue * 100.0 / SUM(total_revenue) OVER (PARTITION BY region), 2) AS pct_of_region_revenue,
    ROUND(total_revenue * 100.0 / SUM(total_revenue) OVER (), 2) AS pct_of_total_revenue,
    -- Rankings
    RANK() OVER (PARTITION BY region ORDER BY total_revenue DESC) AS rank_within_region,
    RANK() OVER (ORDER BY total_revenue DESC) AS global_rank
FROM regional_metrics
ORDER BY region, total_revenue DESC;
