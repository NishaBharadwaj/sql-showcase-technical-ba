-- ============================================================
-- Access Control & IAM Governance Analytics
-- Author: Nisha Bharadwaj | Senior Technical Business Analyst
-- Use Case: Entitlement validation, SoD detection, orphaned accounts
-- Real-world: Based on IAM governance work at Marriott International
-- (Azure AD, Saviynt IGA, RBAC, LDAP entitlement validation)
-- Compatible: Snowflake, PostgreSQL, SQL Server
-- ============================================================


-- -------------------------------------------------------
-- 1. ORPHANED ACCOUNTS — users with access but no active employment
--    Business use: Compliance requirement, security audit
--    Risk: Former employees retaining system access
-- -------------------------------------------------------
SELECT
    ua.user_id,
    ua.username,
    ua.system_name,
    ua.access_role,
    ua.last_access_date,
    e.employment_status,
    e.termination_date,
    DATEDIFF('day', e.termination_date, CURRENT_DATE) AS days_since_termination,
    CASE
        WHEN e.employment_status = 'TERMINATED' AND DATEDIFF('day', e.termination_date, CURRENT_DATE) > 0 THEN 'CRITICAL — Terminated user with active access'
        WHEN e.employment_status IS NULL THEN 'HIGH — No HR record found'
        WHEN e.employment_status = 'ON_LEAVE' AND DATEDIFF('day', ua.last_access_date, CURRENT_DATE) > 90 THEN 'MEDIUM — Long leave, no recent access'
        ELSE 'REVIEW REQUIRED'
    END AS risk_classification
FROM user_access ua
LEFT JOIN hr_employees e ON ua.user_id = e.employee_id
WHERE
    ua.access_status = 'ACTIVE'
    AND (
        e.employment_status = 'TERMINATED'
        OR e.employment_status IS NULL
        OR (e.employment_status = 'ON_LEAVE' AND DATEDIFF('day', ua.last_access_date, CURRENT_DATE) > 90)
    )
ORDER BY risk_classification, days_since_termination DESC;


-- -------------------------------------------------------
-- 2. DORMANT ACCESS — active accounts with no recent login
--    Business use: Access hygiene, license optimization
-- -------------------------------------------------------
SELECT
    u.user_id,
    u.username,
    u.department,
    u.access_role,
    u.account_created_date,
    al.last_login_date,
    DATEDIFF('day', al.last_login_date, CURRENT_DATE) AS days_inactive,
    CASE
        WHEN al.last_login_date IS NULL THEN 'NEVER LOGGED IN'
        WHEN DATEDIFF('day', al.last_login_date, CURRENT_DATE) > 365 THEN 'DORMANT >1 YEAR — Disable recommended'
        WHEN DATEDIFF('day', al.last_login_date, CURRENT_DATE) > 180 THEN 'DORMANT >6 MONTHS — Review required'
        WHEN DATEDIFF('day', al.last_login_date, CURRENT_DATE) > 90 THEN 'DORMANT >90 DAYS — Monitor'
        ELSE 'ACTIVE'
    END AS dormancy_status,
    -- Estimate license waste
    u.license_cost_monthly * (DATEDIFF('day', al.last_login_date, CURRENT_DATE) / 30.0) AS estimated_wasted_cost
FROM users u
LEFT JOIN (
    SELECT user_id, MAX(login_timestamp) AS last_login_date
    FROM access_logs
    GROUP BY user_id
) al ON u.user_id = al.user_id
WHERE u.account_status = 'ACTIVE'
    AND (al.last_login_date IS NULL OR DATEDIFF('day', al.last_login_date, CURRENT_DATE) > 90)
ORDER BY days_inactive DESC NULLS FIRST;


-- -------------------------------------------------------
-- 3. SEGREGATION OF DUTIES (SoD) VIOLATION DETECTION
--    Business use: SOX compliance, fraud prevention
--    Identifies users who hold conflicting roles that should never coexist
-- -------------------------------------------------------
WITH sod_conflicts AS (
    SELECT
        role_a,
        role_b,
        conflict_description,
        risk_level
    FROM sod_conflict_matrix
),
user_role_assignments AS (
    SELECT
        user_id,
        username,
        department,
        STRING_AGG(role_name, ', ') AS all_roles
    FROM user_roles
    WHERE is_active = TRUE
    GROUP BY user_id, username, department
)
SELECT
    ura.user_id,
    ura.username,
    ura.department,
    sc.role_a AS conflicting_role_1,
    sc.role_b AS conflicting_role_2,
    sc.conflict_description,
    sc.risk_level,
    ura.all_roles,
    CURRENT_DATE AS detection_date,
    CASE
        WHEN sc.risk_level = 'HIGH' THEN 'IMMEDIATE ACTION REQUIRED'
        WHEN sc.risk_level = 'MEDIUM' THEN 'REVIEW WITHIN 5 BUSINESS DAYS'
        ELSE 'DOCUMENT AND MONITOR'
    END AS required_action
FROM user_roles ur1
INNER JOIN user_roles ur2 ON ur1.user_id = ur2.user_id AND ur1.role_name != ur2.role_name
INNER JOIN sod_conflicts sc ON ur1.role_name = sc.role_a AND ur2.role_name = sc.role_b
INNER JOIN user_role_assignments ura ON ur1.user_id = ura.user_id
WHERE ur1.is_active = TRUE AND ur2.is_active = TRUE
ORDER BY sc.risk_level DESC, ura.username;


-- -------------------------------------------------------
-- 4. OVER-PROVISIONED ROLES — users with more access than their role requires
--    Business use: Principle of least privilege enforcement
-- -------------------------------------------------------
WITH role_access_baseline AS (
    -- Define expected access per job function
    SELECT
        job_function,
        system_name,
        expected_access_level
    FROM role_access_matrix
),
user_actual_access AS (
    SELECT
        u.user_id,
        u.username,
        u.job_function,
        ua.system_name,
        ua.access_level
    FROM users u
    INNER JOIN user_access ua ON u.user_id = ua.user_id
    WHERE ua.is_active = TRUE
)
SELECT
    uaa.user_id,
    uaa.username,
    uaa.job_function,
    uaa.system_name,
    uaa.access_level AS actual_access,
    rab.expected_access_level AS expected_access,
    CASE
        WHEN uaa.access_level = 'ADMIN' AND rab.expected_access_level = 'READ_ONLY' THEN 'CRITICAL OVER-PROVISION'
        WHEN uaa.access_level = 'WRITE' AND rab.expected_access_level = 'READ_ONLY' THEN 'HIGH OVER-PROVISION'
        WHEN uaa.access_level != rab.expected_access_level THEN 'OVER-PROVISION — REVIEW'
        ELSE 'COMPLIANT'
    END AS provision_status,
    'Remediation: Reduce access to ' || rab.expected_access_level AS remediation_action
FROM user_actual_access uaa
INNER JOIN role_access_baseline rab
    ON uaa.job_function = rab.job_function
    AND uaa.system_name = rab.system_name
WHERE uaa.access_level != rab.expected_access_level
ORDER BY provision_status, uaa.username;


-- -------------------------------------------------------
-- 5. ACCESS CERTIFICATION DASHBOARD — compliance reporting
--    Business use: Quarterly access review, audit evidence
-- -------------------------------------------------------
SELECT
    r.review_period,
    r.reviewer_name,
    r.department,
    COUNT(*) AS total_accounts_reviewed,
    SUM(CASE WHEN r.decision = 'APPROVED' THEN 1 ELSE 0 END) AS approved,
    SUM(CASE WHEN r.decision = 'REVOKED' THEN 1 ELSE 0 END) AS revoked,
    SUM(CASE WHEN r.decision = 'MODIFIED' THEN 1 ELSE 0 END) AS modified,
    SUM(CASE WHEN r.decision IS NULL AND DATEDIFF('day', r.assigned_date, CURRENT_DATE) > 14 THEN 1 ELSE 0 END) AS overdue,
    ROUND(SUM(CASE WHEN r.decision IS NOT NULL THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2) AS completion_pct,
    ROUND(SUM(CASE WHEN r.decision = 'REVOKED' THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2) AS revocation_rate,
    -- Benchmark against prior quarter
    LAG(ROUND(SUM(CASE WHEN r.decision = 'REVOKED' THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2))
        OVER (PARTITION BY r.department ORDER BY r.review_period) AS prior_quarter_revocation_rate
FROM access_reviews r
GROUP BY r.review_period, r.reviewer_name, r.department
ORDER BY r.review_period DESC, r.department;
