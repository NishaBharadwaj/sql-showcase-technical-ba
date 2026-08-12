-- ============================================================
-- Data Quality Validation Framework
-- Author: Nisha Bharadwaj | Senior Technical Business Analyst
-- Use Case: Enterprise data governance, compliance auditing
-- Real-world: Based on frameworks I built at Marriott International
-- that caught a $200,000+ compliance gap through field-level validation
-- Compatible: Snowflake, PostgreSQL, SQL Server
-- ============================================================


-- -------------------------------------------------------
-- 1. COMPLETENESS CHECK — detect missing required fields
--    Business use: Ensure data meets SLA completeness standards
-- -------------------------------------------------------
SELECT
    'user_profiles' AS table_name,
    COUNT(*) AS total_records,
    COUNT(user_id) AS user_id_populated,
    COUNT(email) AS email_populated,
    COUNT(department_code) AS department_populated,
    COUNT(manager_id) AS manager_populated,
    COUNT(access_role) AS role_populated,
    -- Calculate completeness percentage for each field
    ROUND(COUNT(email) * 100.0 / NULLIF(COUNT(*), 0), 2) AS email_completeness_pct,
    ROUND(COUNT(department_code) * 100.0 / NULLIF(COUNT(*), 0), 2) AS dept_completeness_pct,
    ROUND(COUNT(access_role) * 100.0 / NULLIF(COUNT(*), 0), 2) AS role_completeness_pct,
    -- Flag records below 95% completeness threshold
    CASE
        WHEN COUNT(email) * 100.0 / NULLIF(COUNT(*), 0) < 95 THEN 'BELOW THRESHOLD'
        ELSE 'PASSING'
    END AS completeness_status
FROM user_profiles
WHERE is_active = TRUE;


-- -------------------------------------------------------
-- 2. CONSISTENCY CHECK — cross-system field-level validation
--    Business use: Detect silent sync failures between systems
--    Real-world: This exact pattern caught the LDAP sync failure at Marriott
--    where field values silently dropped during sync — row counts matched
--    but attribute values were corrupted
-- -------------------------------------------------------
SELECT
    a.user_id,
    a.department_code AS source_system_dept,
    b.department_code AS target_system_dept,
    a.access_role AS source_system_role,
    b.access_role AS target_system_role,
    a.manager_id AS source_manager,
    b.manager_id AS target_manager,
    -- Detect field-level discrepancies
    CASE WHEN a.department_code != b.department_code THEN 'MISMATCH' ELSE 'OK' END AS dept_sync_status,
    CASE WHEN a.access_role != b.access_role THEN 'MISMATCH' ELSE 'OK' END AS role_sync_status,
    CASE WHEN a.manager_id != b.manager_id THEN 'MISMATCH' ELSE 'OK' END AS manager_sync_status,
    -- Overall record health
    CASE
        WHEN a.department_code != b.department_code
          OR a.access_role != b.access_role
          OR a.manager_id != b.manager_id
        THEN 'FIELD_LEVEL_DISCREPANCY'
        ELSE 'CONSISTENT'
    END AS record_health_status
FROM source_system_users a
INNER JOIN target_system_users b ON a.user_id = b.user_id
WHERE
    -- Only flag actual mismatches — not nulls
    (a.department_code != b.department_code
    OR a.access_role != b.access_role
    OR a.manager_id != b.manager_id)
ORDER BY record_health_status DESC, a.user_id;


-- -------------------------------------------------------
-- 3. ANOMALY DETECTION — statistical outlier identification
--    Business use: Detect unusual access patterns, fraud signals
-- -------------------------------------------------------
WITH user_access_stats AS (
    SELECT
        user_id,
        COUNT(*) AS total_access_events,
        COUNT(DISTINCT system_accessed) AS unique_systems,
        COUNT(DISTINCT DATE(access_timestamp)) AS active_days,
        AVG(COUNT(*)) OVER () AS avg_access_events,
        STDDEV(COUNT(*)) OVER () AS stddev_access_events
    FROM access_logs
    WHERE access_timestamp >= DATEADD('day', -30, CURRENT_DATE)
    GROUP BY user_id
)
SELECT
    user_id,
    total_access_events,
    unique_systems,
    active_days,
    ROUND(avg_access_events, 2) AS population_avg,
    ROUND(stddev_access_events, 2) AS population_stddev,
    ROUND((total_access_events - avg_access_events) / NULLIF(stddev_access_events, 0), 2) AS z_score,
    CASE
        WHEN ABS((total_access_events - avg_access_events) / NULLIF(stddev_access_events, 0)) > 3 THEN 'HIGH ANOMALY — Investigate'
        WHEN ABS((total_access_events - avg_access_events) / NULLIF(stddev_access_events, 0)) > 2 THEN 'MODERATE ANOMALY — Monitor'
        ELSE 'NORMAL'
    END AS anomaly_flag
FROM user_access_stats
WHERE ABS((total_access_events - avg_access_events) / NULLIF(stddev_access_events, 0)) > 2
ORDER BY z_score DESC;


-- -------------------------------------------------------
-- 4. DUPLICATE DETECTION with fuzzy matching
--    Business use: Master data management, deduplication
-- -------------------------------------------------------
WITH duplicate_candidates AS (
    SELECT
        a.user_id AS user_id_1,
        b.user_id AS user_id_2,
        a.email AS email_1,
        b.email AS email_2,
        a.first_name AS first_name_1,
        b.first_name AS first_name_2,
        a.last_name AS last_name_1,
        b.last_name AS last_name_2,
        -- Exact email match
        CASE WHEN LOWER(a.email) = LOWER(b.email) THEN 1 ELSE 0 END AS email_match,
        -- Same last name
        CASE WHEN LOWER(a.last_name) = LOWER(b.last_name) THEN 1 ELSE 0 END AS lastname_match,
        -- Same department
        CASE WHEN a.department_code = b.department_code THEN 1 ELSE 0 END AS dept_match
    FROM users a
    INNER JOIN users b ON a.user_id < b.user_id  -- Avoid self-joins and duplicates
    WHERE LOWER(a.last_name) = LOWER(b.last_name)  -- Pre-filter for performance
)
SELECT
    *,
    (email_match + lastname_match + dept_match) AS match_score,
    CASE
        WHEN email_match = 1 THEN 'HIGH CONFIDENCE DUPLICATE'
        WHEN lastname_match = 1 AND dept_match = 1 THEN 'POSSIBLE DUPLICATE'
        ELSE 'LOW CONFIDENCE'
    END AS duplicate_classification
FROM duplicate_candidates
WHERE (email_match + lastname_match + dept_match) >= 2
ORDER BY match_score DESC;


-- -------------------------------------------------------
-- 5. DATA FRESHNESS CHECK — monitor stale data pipelines
--    Business use: SLA monitoring, pipeline health dashboards
-- -------------------------------------------------------
SELECT
    table_name,
    last_updated_at,
    DATEDIFF('hour', last_updated_at, CURRENT_TIMESTAMP) AS hours_since_update,
    expected_refresh_hours,
    CASE
        WHEN DATEDIFF('hour', last_updated_at, CURRENT_TIMESTAMP) > expected_refresh_hours * 2 THEN 'CRITICAL — Data severely stale'
        WHEN DATEDIFF('hour', last_updated_at, CURRENT_TIMESTAMP) > expected_refresh_hours THEN 'WARNING — Refresh overdue'
        ELSE 'OK — Within SLA'
    END AS freshness_status,
    record_count,
    LAG(record_count) OVER (PARTITION BY table_name ORDER BY last_updated_at) AS previous_record_count,
    record_count - LAG(record_count) OVER (PARTITION BY table_name ORDER BY last_updated_at) AS record_count_delta,
    -- Alert if record count drops significantly (possible data loss)
    CASE
        WHEN record_count < LAG(record_count) OVER (PARTITION BY table_name ORDER BY last_updated_at) * 0.9
        THEN 'ALERT — Record count dropped >10%'
        ELSE 'NORMAL'
    END AS volume_anomaly_flag
FROM data_pipeline_monitoring
ORDER BY freshness_status DESC, hours_since_update DESC;


-- -------------------------------------------------------
-- 6. COMPREHENSIVE DATA QUALITY SCORECARD
--    Business use: Executive reporting on data governance health
-- -------------------------------------------------------
WITH quality_metrics AS (
    SELECT
        'Completeness' AS metric_category,
        'Email field populated' AS metric_name,
        ROUND(COUNT(email) * 100.0 / NULLIF(COUNT(*), 0), 2) AS score,
        95.0 AS threshold,
        COUNT(*) AS total_records
    FROM user_profiles WHERE is_active = TRUE

    UNION ALL

    SELECT
        'Consistency',
        'Cross-system sync accuracy',
        ROUND((COUNT(*) - SUM(CASE WHEN dept_sync_status = 'MISMATCH' THEN 1 ELSE 0 END)) * 100.0 / NULLIF(COUNT(*), 0), 2),
        98.0,
        COUNT(*)
    FROM cross_system_validation

    UNION ALL

    SELECT
        'Timeliness',
        'Pipeline freshness within SLA',
        ROUND(SUM(CASE WHEN freshness_status = 'OK — Within SLA' THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2),
        99.0,
        COUNT(*)
    FROM data_pipeline_monitoring
)
SELECT
    metric_category,
    metric_name,
    score AS current_score,
    threshold AS target_threshold,
    total_records,
    CASE
        WHEN score >= threshold THEN 'PASSING'
        WHEN score >= threshold * 0.95 THEN 'AT RISK'
        ELSE 'FAILING'
    END AS status,
    ROUND(threshold - score, 2) AS gap_to_threshold
FROM quality_metrics
ORDER BY status DESC, gap_to_threshold DESC;
