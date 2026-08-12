-- ============================================================
-- Window Functions for Business Analysis
-- Author: Nisha Bharadwaj | Senior Technical Business Analyst
-- Use Case: Sales performance ranking, trend analysis, YoY comparison
-- Compatible: Snowflake, PostgreSQL, SQL Server, BigQuery
-- ============================================================


-- -------------------------------------------------------
-- 1. RANK employees by sales performance within each region
--    Business use: Identify top/bottom performers per territory
-- -------------------------------------------------------
SELECT
    employee_id,
    employee_name,
    region,
    total_sales,
    RANK() OVER (PARTITION BY region ORDER BY total_sales DESC) AS rank_in_region,
    DENSE_RANK() OVER (PARTITION BY region ORDER BY total_sales DESC) AS dense_rank_in_region,
    PERCENT_RANK() OVER (PARTITION BY region ORDER BY total_sales) AS percentile_in_region,
    NTILE(4) OVER (PARTITION BY region ORDER BY total_sales DESC) AS performance_quartile
FROM employee_sales
WHERE fiscal_year = 2025;


-- -------------------------------------------------------
-- 2. RUNNING TOTALS and moving averages
--    Business use: Revenue trend tracking, cumulative KPI monitoring
-- -------------------------------------------------------
SELECT
    sale_date,
    daily_revenue,
    SUM(daily_revenue) OVER (ORDER BY sale_date ROWS UNBOUNDED PRECEDING) AS cumulative_revenue,
    AVG(daily_revenue) OVER (ORDER BY sale_date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS rolling_7day_avg,
    AVG(daily_revenue) OVER (ORDER BY sale_date ROWS BETWEEN 29 PRECEDING AND CURRENT ROW) AS rolling_30day_avg,
    daily_revenue - LAG(daily_revenue, 1) OVER (ORDER BY sale_date) AS day_over_day_change,
    ROUND(
        (daily_revenue - LAG(daily_revenue, 1) OVER (ORDER BY sale_date)) /
        NULLIF(LAG(daily_revenue, 1) OVER (ORDER BY sale_date), 0) * 100, 2
    ) AS day_over_day_pct_change
FROM daily_sales
ORDER BY sale_date;


-- -------------------------------------------------------
-- 3. YEAR-OVER-YEAR comparison using LAG
--    Business use: Executive KPI reporting, budget vs actuals
-- -------------------------------------------------------
WITH monthly_revenue AS (
    SELECT
        DATE_TRUNC('month', order_date) AS month,
        SUM(order_amount) AS revenue
    FROM orders
    GROUP BY 1
)
SELECT
    month,
    revenue AS current_revenue,
    LAG(revenue, 12) OVER (ORDER BY month) AS prior_year_revenue,
    revenue - LAG(revenue, 12) OVER (ORDER BY month) AS yoy_change,
    ROUND(
        (revenue - LAG(revenue, 12) OVER (ORDER BY month)) /
        NULLIF(LAG(revenue, 12) OVER (ORDER BY month), 0) * 100, 2
    ) AS yoy_growth_pct,
    LEAD(revenue, 1) OVER (ORDER BY month) AS next_month_revenue
FROM monthly_revenue
ORDER BY month;


-- -------------------------------------------------------
-- 4. FIRST and LAST value in a window
--    Business use: Track when a user first/last accessed a system
-- -------------------------------------------------------
SELECT
    user_id,
    access_date,
    system_name,
    FIRST_VALUE(access_date) OVER (
        PARTITION BY user_id ORDER BY access_date
        ROWS UNBOUNDED PRECEDING
    ) AS first_access_date,
    LAST_VALUE(access_date) OVER (
        PARTITION BY user_id ORDER BY access_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    ) AS last_access_date,
    DATEDIFF('day',
        FIRST_VALUE(access_date) OVER (PARTITION BY user_id ORDER BY access_date ROWS UNBOUNDED PRECEDING),
        access_date
    ) AS days_since_first_access
FROM user_access_log
ORDER BY user_id, access_date;


-- -------------------------------------------------------
-- 5. GAPS AND ISLANDS — detecting consecutive activity periods
--    Business use: Identify continuous subscription periods, access gaps
-- -------------------------------------------------------
WITH user_activity AS (
    SELECT
        user_id,
        activity_date,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY activity_date) AS rn,
        DATEADD('day', -ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY activity_date), activity_date) AS grp
    FROM daily_user_activity
),
activity_groups AS (
    SELECT
        user_id,
        grp,
        MIN(activity_date) AS period_start,
        MAX(activity_date) AS period_end,
        COUNT(*) AS consecutive_days
    FROM user_activity
    GROUP BY user_id, grp
)
SELECT
    user_id,
    period_start,
    period_end,
    consecutive_days,
    DATEDIFF('day', period_end, LEAD(period_start) OVER (PARTITION BY user_id ORDER BY period_start)) AS gap_days_to_next_period
FROM activity_groups
ORDER BY user_id, period_start;


-- -------------------------------------------------------
-- 6. PERCENTILE distribution for salary/compensation analysis
--    Business use: HR analytics, compensation benchmarking
-- -------------------------------------------------------
SELECT
    department,
    employee_id,
    salary,
    PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY salary) OVER (PARTITION BY department) AS p25_salary,
    PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY salary) OVER (PARTITION BY department) AS median_salary,
    PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY salary) OVER (PARTITION BY department) AS p75_salary,
    PERCENTILE_CONT(0.90) WITHIN GROUP (ORDER BY salary) OVER (PARTITION BY department) AS p90_salary,
    CASE
        WHEN salary < PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY salary) OVER (PARTITION BY department) THEN 'Below P25'
        WHEN salary < PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY salary) OVER (PARTITION BY department) THEN 'P25-P50'
        WHEN salary < PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY salary) OVER (PARTITION BY department) THEN 'P50-P75'
        ELSE 'Above P75'
    END AS salary_band
FROM employees
ORDER BY department, salary;
