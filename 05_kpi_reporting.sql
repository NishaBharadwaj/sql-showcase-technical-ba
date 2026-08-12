-- ============================================================
-- Business KPI Reporting & Executive Dashboards
-- Author: Nisha Bharadwaj | Senior Technical Business Analyst
-- Use Case: Executive dashboards, cohort analysis, revenue analytics
-- Compatible: Snowflake, PostgreSQL, SQL Server, BigQuery
-- ============================================================


-- -------------------------------------------------------
-- 1. COHORT RETENTION ANALYSIS
--    Business use: Customer lifetime value, churn analysis
-- -------------------------------------------------------
WITH cohort_data AS (
    SELECT
        user_id,
        DATE_TRUNC('month', first_purchase_date) AS cohort_month,
        DATE_TRUNC('month', order_date) AS activity_month
    FROM orders o
    INNER JOIN (
        SELECT user_id, MIN(order_date) AS first_purchase_date
        FROM orders
        GROUP BY user_id
    ) first_purchase ON o.user_id = first_purchase.user_id
),
cohort_sizes AS (
    SELECT cohort_month, COUNT(DISTINCT user_id) AS cohort_size
    FROM cohort_data
    GROUP BY cohort_month
),
retention_data AS (
    SELECT
        cd.cohort_month,
        DATEDIFF('month', cd.cohort_month, cd.activity_month) AS months_since_acquisition,
        COUNT(DISTINCT cd.user_id) AS retained_users
    FROM cohort_data cd
    GROUP BY cd.cohort_month, months_since_acquisition
)
SELECT
    rd.cohort_month,
    cs.cohort_size,
    rd.months_since_acquisition,
    rd.retained_users,
    ROUND(rd.retained_users * 100.0 / NULLIF(cs.cohort_size, 0), 2) AS retention_rate
FROM retention_data rd
INNER JOIN cohort_sizes cs ON rd.cohort_month = cs.cohort_month
ORDER BY rd.cohort_month, rd.months_since_acquisition;


-- -------------------------------------------------------
-- 2. REVENUE WATERFALL — tracking changes between periods
--    Business use: Executive financial reporting, budget variance
-- -------------------------------------------------------
WITH current_period AS (
    SELECT category, SUM(revenue) AS current_revenue
    FROM sales WHERE period = 'Q2_2025'
    GROUP BY category
),
prior_period AS (
    SELECT category, SUM(revenue) AS prior_revenue
    FROM sales WHERE period = 'Q1_2025'
    GROUP BY category
)
SELECT
    COALESCE(cp.category, pp.category) AS category,
    COALESCE(pp.prior_revenue, 0) AS prior_period_revenue,
    COALESCE(cp.current_revenue, 0) AS current_period_revenue,
    COALESCE(cp.current_revenue, 0) - COALESCE(pp.prior_revenue, 0) AS absolute_change,
    ROUND(
        (COALESCE(cp.current_revenue, 0) - COALESCE(pp.prior_revenue, 0)) /
        NULLIF(COALESCE(pp.prior_revenue, 0), 0) * 100, 2
    ) AS pct_change,
    CASE
        WHEN cp.current_revenue > pp.prior_revenue THEN '▲ Growth'
        WHEN cp.current_revenue < pp.prior_revenue THEN '▼ Decline'
        ELSE '→ Flat'
    END AS trend,
    SUM(COALESCE(cp.current_revenue, 0) - COALESCE(pp.prior_revenue, 0))
        OVER (ORDER BY COALESCE(cp.current_revenue, 0) - COALESCE(pp.prior_revenue, 0) DESC
              ROWS UNBOUNDED PRECEDING) AS cumulative_impact
FROM current_period cp
FULL OUTER JOIN prior_period pp ON cp.category = pp.category
ORDER BY absolute_change DESC;


-- -------------------------------------------------------
-- 3. EXECUTIVE KPI SCORECARD
--    Business use: C-suite dashboard, OKR tracking
-- -------------------------------------------------------
WITH kpi_calculations AS (
    SELECT
        'Revenue' AS kpi_name,
        SUM(CASE WHEN period = 'CURRENT' THEN amount ELSE 0 END) AS current_value,
        SUM(CASE WHEN period = 'TARGET' THEN amount ELSE 0 END) AS target_value,
        SUM(CASE WHEN period = 'PRIOR_YEAR' THEN amount ELSE 0 END) AS prior_year_value
    FROM revenue_metrics

    UNION ALL

    SELECT
        'Customer Satisfaction (NPS)',
        AVG(CASE WHEN survey_date >= DATEADD('day', -30, CURRENT_DATE) THEN nps_score END),
        75.0,
        AVG(CASE WHEN survey_date BETWEEN DATEADD('day', -395, CURRENT_DATE) AND DATEADD('day', -365, CURRENT_DATE) THEN nps_score END)
    FROM nps_surveys

    UNION ALL

    SELECT
        'System Uptime %',
        ROUND(SUM(CASE WHEN status = 'UP' THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2),
        99.9,
        NULL
    FROM system_health_checks
    WHERE check_date >= DATEADD('day', -30, CURRENT_DATE)
)
SELECT
    kpi_name,
    ROUND(current_value, 2) AS current_value,
    ROUND(target_value, 2) AS target,
    ROUND(current_value * 100.0 / NULLIF(target_value, 0), 1) AS pct_of_target,
    ROUND(prior_year_value, 2) AS prior_year,
    ROUND((current_value - prior_year_value) / NULLIF(prior_year_value, 0) * 100, 1) AS yoy_growth_pct,
    CASE
        WHEN current_value >= target_value THEN '🟢 On Target'
        WHEN current_value >= target_value * 0.9 THEN '🟡 At Risk'
        ELSE '🔴 Below Target'
    END AS rag_status
FROM kpi_calculations;


-- -------------------------------------------------------
-- 4. FUNNEL ANALYSIS — conversion tracking
--    Business use: Product analytics, sales pipeline, GTM metrics
-- -------------------------------------------------------
WITH funnel_stages AS (
    SELECT 'Awareness' AS stage, 1 AS stage_order, COUNT(DISTINCT session_id) AS users
    FROM web_sessions WHERE event_type = 'PAGE_VIEW'

    UNION ALL

    SELECT 'Consideration', 2, COUNT(DISTINCT user_id)
    FROM web_events WHERE event_type = 'PRODUCT_VIEW'

    UNION ALL

    SELECT 'Intent', 3, COUNT(DISTINCT user_id)
    FROM web_events WHERE event_type = 'ADD_TO_CART'

    UNION ALL

    SELECT 'Purchase', 4, COUNT(DISTINCT user_id)
    FROM orders WHERE order_status = 'COMPLETED'
)
SELECT
    stage,
    stage_order,
    users,
    LAG(users) OVER (ORDER BY stage_order) AS prior_stage_users,
    ROUND(users * 100.0 / NULLIF(FIRST_VALUE(users) OVER (ORDER BY stage_order), 0), 2) AS overall_conversion_pct,
    ROUND(users * 100.0 / NULLIF(LAG(users) OVER (ORDER BY stage_order), 0), 2) AS step_conversion_pct,
    LAG(users) OVER (ORDER BY stage_order) - users AS users_dropped
FROM funnel_stages
ORDER BY stage_order;
