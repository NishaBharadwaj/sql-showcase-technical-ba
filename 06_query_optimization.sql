-- ============================================================
-- Query Optimization Patterns
-- Author: Nisha Bharadwaj | Senior Technical Business Analyst
-- Use Case: Performance tuning, large dataset handling
-- Real-world: Reduced Power BI dashboard latency 40% at Marriott
-- through these optimization patterns in Snowflake
-- Compatible: Snowflake, PostgreSQL, SQL Server
-- ============================================================


-- -------------------------------------------------------
-- 1. CTE vs SUBQUERY — when to use each
--    Tip: CTEs improve readability; subqueries sometimes perform better
-- -------------------------------------------------------

-- LESS OPTIMAL — nested subquery, hard to read and debug
SELECT user_id, total_spend
FROM (
    SELECT user_id, SUM(amount) AS total_spend
    FROM (
        SELECT user_id, amount FROM orders WHERE status = 'COMPLETED'
    ) completed_orders
    GROUP BY user_id
) user_totals
WHERE total_spend > 1000;

-- MORE OPTIMAL — CTE version, readable and maintainable
WITH completed_orders AS (
    SELECT user_id, amount
    FROM orders
    WHERE status = 'COMPLETED'
),
user_totals AS (
    SELECT user_id, SUM(amount) AS total_spend
    FROM completed_orders
    GROUP BY user_id
)
SELECT user_id, total_spend
FROM user_totals
WHERE total_spend > 1000
ORDER BY total_spend DESC;


-- -------------------------------------------------------
-- 2. AVOID SELECT * — always specify columns
--    Performance: Reduces I/O, enables pruning in columnar databases
-- -------------------------------------------------------

-- BAD — pulls all columns including unnecessary ones
SELECT * FROM user_access_log WHERE access_date >= '2025-01-01';

-- GOOD — only what you need
SELECT
    user_id,
    system_name,
    access_timestamp,
    access_type
FROM user_access_log
WHERE access_date >= '2025-01-01';


-- -------------------------------------------------------
-- 3. FILTER EARLY — push predicates as early as possible
--    Reduces rows processed at each step
-- -------------------------------------------------------

-- LESS OPTIMAL — join first, filter after
SELECT u.user_id, u.department, al.access_count
FROM users u
INNER JOIN (
    SELECT user_id, COUNT(*) AS access_count
    FROM access_logs
    GROUP BY user_id
) al ON u.user_id = al.user_id
WHERE u.department = 'FINANCE'
    AND u.is_active = TRUE;

-- MORE OPTIMAL — filter before joining
WITH finance_users AS (
    SELECT user_id, department
    FROM users
    WHERE department = 'FINANCE'
        AND is_active = TRUE  -- Filter applied at source
),
user_access AS (
    SELECT user_id, COUNT(*) AS access_count
    FROM access_logs
    WHERE access_date >= DATEADD('day', -90, CURRENT_DATE)  -- Filter applied at source
    GROUP BY user_id
)
SELECT fu.user_id, fu.department, ua.access_count
FROM finance_users fu
INNER JOIN user_access ua ON fu.user_id = ua.user_id;


-- -------------------------------------------------------
-- 4. INCREMENTAL LOAD PATTERN — only process new/changed data
--    Real-world: Used this pattern to reduce Snowflake query cost at Marriott
-- -------------------------------------------------------
-- Track last processed timestamp
CREATE TABLE IF NOT EXISTS pipeline_watermarks (
    table_name VARCHAR(100),
    last_processed_at TIMESTAMP,
    last_run_rows_processed INT
);

-- Incremental load query — only process records since last run
WITH last_watermark AS (
    SELECT COALESCE(MAX(last_processed_at), '2020-01-01'::TIMESTAMP) AS watermark
    FROM pipeline_watermarks
    WHERE table_name = 'user_access_log'
),
new_records AS (
    SELECT al.*
    FROM access_logs al
    CROSS JOIN last_watermark lw
    WHERE al.created_at > lw.watermark  -- Only new records
)
INSERT INTO access_summary
SELECT
    user_id,
    DATE(access_timestamp) AS access_date,
    COUNT(*) AS daily_access_count,
    COUNT(DISTINCT system_name) AS unique_systems,
    MAX(access_timestamp) AS last_access_time
FROM new_records
GROUP BY user_id, DATE(access_timestamp);


-- -------------------------------------------------------
-- 5. USING QUALIFY instead of nested WHERE for window functions
--    Snowflake-specific: Cleaner than wrapping in a subquery
-- -------------------------------------------------------

-- STANDARD SQL — requires subquery wrapper
SELECT * FROM (
    SELECT
        user_id,
        system_name,
        access_date,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY access_date DESC) AS rn
    FROM access_logs
) ranked
WHERE rn = 1;

-- SNOWFLAKE QUALIFY — cleaner and more efficient
SELECT
    user_id,
    system_name,
    access_date,
    ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY access_date DESC) AS rn
FROM access_logs
QUALIFY ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY access_date DESC) = 1;


-- -------------------------------------------------------
-- 6. PIVOT — transform rows to columns for reporting
--    Business use: Monthly/quarterly breakdown tables
-- -------------------------------------------------------
SELECT
    department,
    SUM(CASE WHEN MONTH(access_date) = 1 THEN access_count ELSE 0 END) AS jan,
    SUM(CASE WHEN MONTH(access_date) = 2 THEN access_count ELSE 0 END) AS feb,
    SUM(CASE WHEN MONTH(access_date) = 3 THEN access_count ELSE 0 END) AS mar,
    SUM(CASE WHEN MONTH(access_date) = 4 THEN access_count ELSE 0 END) AS apr,
    SUM(CASE WHEN MONTH(access_date) = 5 THEN access_count ELSE 0 END) AS may,
    SUM(CASE WHEN MONTH(access_date) = 6 THEN access_count ELSE 0 END) AS jun,
    SUM(access_count) AS ytd_total
FROM (
    SELECT u.department, al.access_date, COUNT(*) AS access_count
    FROM users u
    INNER JOIN access_logs al ON u.user_id = al.user_id
    WHERE YEAR(al.access_date) = 2025
    GROUP BY u.department, al.access_date
) dept_access
GROUP BY department
ORDER BY ytd_total DESC;
