-- ============================================================
-- Recursive CTEs for Hierarchical Data Analysis
-- Author: Nisha Bharadwaj | Senior Technical Business Analyst
-- Use Case: Org charts, access inheritance, category hierarchies
-- Compatible: Snowflake, PostgreSQL, SQL Server
-- ============================================================


-- -------------------------------------------------------
-- 1. ORGANIZATIONAL HIERARCHY traversal
--    Business use: Reporting chain analysis, span of control
-- -------------------------------------------------------
WITH RECURSIVE org_hierarchy AS (
    -- Anchor: start with top-level executives (no manager)
    SELECT
        employee_id,
        employee_name,
        manager_id,
        department,
        title,
        0 AS level,
        CAST(employee_name AS VARCHAR(1000)) AS reporting_path
    FROM employees
    WHERE manager_id IS NULL

    UNION ALL

    -- Recursive: join each employee to their manager
    SELECT
        e.employee_id,
        e.employee_name,
        e.manager_id,
        e.department,
        e.title,
        oh.level + 1,
        CONCAT(oh.reporting_path, ' > ', e.employee_name)
    FROM employees e
    INNER JOIN org_hierarchy oh ON e.manager_id = oh.employee_id
    WHERE oh.level < 10  -- Safety limit to prevent infinite loops
)
SELECT
    employee_id,
    REPEAT('  ', level) || employee_name AS indented_name,
    title,
    department,
    level AS org_level,
    reporting_path
FROM org_hierarchy
ORDER BY reporting_path;


-- -------------------------------------------------------
-- 2. ACCESS INHERITANCE chain
--    Business use: IAM governance — trace how a user gained access
--    Real-world: Based on my entitlement validation work at Marriott
-- -------------------------------------------------------
WITH RECURSIVE access_chain AS (
    -- Anchor: direct role assignments
    SELECT
        user_id,
        role_id,
        role_name,
        assigned_via,
        NULL::VARCHAR AS parent_role,
        0 AS inheritance_depth,
        CAST(role_name AS VARCHAR(1000)) AS access_path
    FROM user_role_assignments
    WHERE assignment_type = 'DIRECT'

    UNION ALL

    -- Recursive: inherited roles through role hierarchy
    SELECT
        ac.user_id,
        rh.child_role_id,
        r.role_name,
        'INHERITED' AS assigned_via,
        ac.role_name AS parent_role,
        ac.inheritance_depth + 1,
        CONCAT(ac.access_path, ' -> ', r.role_name)
    FROM access_chain ac
    INNER JOIN role_hierarchy rh ON ac.role_id = rh.parent_role_id
    INNER JOIN roles r ON rh.child_role_id = r.role_id
    WHERE ac.inheritance_depth < 5
)
SELECT
    user_id,
    role_name,
    assigned_via,
    parent_role,
    inheritance_depth,
    access_path
FROM access_chain
ORDER BY user_id, inheritance_depth, role_name;


-- -------------------------------------------------------
-- 3. CATEGORY hierarchy with rollup
--    Business use: Product taxonomy, cost center rollups
-- -------------------------------------------------------
WITH RECURSIVE category_tree AS (
    SELECT
        category_id,
        category_name,
        parent_category_id,
        0 AS depth,
        CAST(category_name AS VARCHAR(500)) AS full_path,
        category_id AS root_id
    FROM product_categories
    WHERE parent_category_id IS NULL

    UNION ALL

    SELECT
        c.category_id,
        c.category_name,
        c.parent_category_id,
        ct.depth + 1,
        CONCAT(ct.full_path, ' / ', c.category_name),
        ct.root_id
    FROM product_categories c
    INNER JOIN category_tree ct ON c.parent_category_id = ct.category_id
),
category_revenue AS (
    SELECT
        p.category_id,
        SUM(oi.quantity * oi.unit_price) AS direct_revenue
    FROM products p
    INNER JOIN order_items oi ON p.product_id = oi.product_id
    GROUP BY p.category_id
)
SELECT
    ct.category_id,
    REPEAT('  ', ct.depth) || ct.category_name AS indented_category,
    ct.full_path,
    ct.depth,
    COALESCE(cr.direct_revenue, 0) AS direct_revenue,
    SUM(COALESCE(cr2.direct_revenue, 0)) OVER (PARTITION BY ct.root_id) AS total_tree_revenue
FROM category_tree ct
LEFT JOIN category_revenue cr ON ct.category_id = cr.category_id
LEFT JOIN category_tree ct2 ON ct2.full_path LIKE ct.full_path || '%'
LEFT JOIN category_revenue cr2 ON ct2.category_id = cr2.category_id
ORDER BY ct.full_path;


-- -------------------------------------------------------
-- 4. FIBONACCI sequence — demonstrating recursive logic
--    Business use: Understanding recursive CTEs, interview prep
-- -------------------------------------------------------
WITH RECURSIVE fibonacci AS (
    SELECT 1 AS n, 0 AS fib_value, 1 AS next_value
    UNION ALL
    SELECT n + 1, next_value, fib_value + next_value
    FROM fibonacci
    WHERE n < 20
)
SELECT n, fib_value
FROM fibonacci;
