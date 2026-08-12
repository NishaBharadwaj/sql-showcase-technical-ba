"""
Sample Data Generator & SQL Runner
Author: Nisha Bharadwaj | Senior Technical Business Analyst
Description: Creates SQLite database with sample data to run all SQL showcase queries
Usage: python setup_sample_data.py
"""

import sqlite3
import random
from datetime import datetime, timedelta
import os

DB_PATH = "sample_data.db"

def create_connection():
    return sqlite3.connect(DB_PATH)

def generate_date(start_days_ago=365, end_days_ago=0):
    start = datetime.now() - timedelta(days=start_days_ago)
    end = datetime.now() - timedelta(days=end_days_ago)
    return (start + (end - start) * random.random()).strftime('%Y-%m-%d')

def setup_database():
    conn = create_connection()
    cursor = conn.cursor()

    print("Creating tables...")

    # Users table
    cursor.execute("""
    CREATE TABLE IF NOT EXISTS users (
        user_id INTEGER PRIMARY KEY,
        username TEXT NOT NULL,
        email TEXT,
        department TEXT,
        job_function TEXT,
        manager_id INTEGER,
        account_status TEXT DEFAULT 'ACTIVE',
        account_created_date TEXT,
        is_active INTEGER DEFAULT 1,
        salary REAL,
        license_cost_monthly REAL DEFAULT 50.0
    )""")

    # User access table
    cursor.execute("""
    CREATE TABLE IF NOT EXISTS user_access (
        access_id INTEGER PRIMARY KEY,
        user_id INTEGER,
        system_name TEXT,
        access_role TEXT,
        access_level TEXT,
        access_status TEXT DEFAULT 'ACTIVE',
        last_access_date TEXT,
        granted_date TEXT
    )""")

    # Access logs table
    cursor.execute("""
    CREATE TABLE IF NOT EXISTS access_logs (
        log_id INTEGER PRIMARY KEY,
        user_id INTEGER,
        system_name TEXT,
        access_type TEXT,
        access_timestamp TEXT,
        access_date TEXT,
        created_at TEXT
    )""")

    # Orders table
    cursor.execute("""
    CREATE TABLE IF NOT EXISTS orders (
        order_id INTEGER PRIMARY KEY,
        user_id INTEGER,
        customer_id INTEGER,
        order_date TEXT,
        order_amount REAL,
        order_value REAL,
        order_status TEXT,
        region TEXT,
        country TEXT,
        city TEXT,
        category TEXT,
        period TEXT
    )""")

    # Monthly sales
    cursor.execute("""
    CREATE TABLE IF NOT EXISTS monthly_sales (
        id INTEGER PRIMARY KEY,
        sale_month TEXT,
        monthly_revenue REAL,
        period TEXT,
        amount REAL
    )""")

    # HR employees
    cursor.execute("""
    CREATE TABLE IF NOT EXISTS hr_employees (
        employee_id INTEGER PRIMARY KEY,
        employment_status TEXT,
        termination_date TEXT,
        department TEXT
    )""")

    print("Inserting sample data...")

    departments = ['FINANCE', 'ENGINEERING', 'MARKETING', 'SALES', 'HR', 'LEGAL', 'OPERATIONS']
    systems = ['Azure AD', 'Snowflake', 'Tableau', 'Power BI', 'Saviynt IGA', 'Jira', 'Confluence']
    roles = ['READ_ONLY', 'CONTRIBUTOR', 'WRITE', 'ADMIN']
    job_functions = ['Analyst', 'Senior Analyst', 'Manager', 'Director', 'VP']

    # Insert 200 users
    users = []
    for i in range(1, 201):
        dept = random.choice(departments)
        users.append((
            i, f'user_{i:03d}', f'user{i}@company.com',
            dept, random.choice(job_functions),
            random.randint(1, 20) if i > 20 else None,
            'ACTIVE' if random.random() > 0.05 else 'INACTIVE',
            generate_date(730, 30),
            1 if random.random() > 0.05 else 0,
            random.uniform(60000, 200000),
            random.choice([25, 50, 100, 200])
        ))

    cursor.executemany("""
        INSERT OR IGNORE INTO users VALUES (?,?,?,?,?,?,?,?,?,?,?)
    """, users)

    # Insert user access records
    access_records = []
    for i in range(1, 501):
        user_id = random.randint(1, 200)
        access_records.append((
            i, user_id, random.choice(systems),
            random.choice(['VIEWER', 'CONTRIBUTOR', 'ADMIN', 'OWNER']),
            random.choice(roles),
            'ACTIVE' if random.random() > 0.1 else 'INACTIVE',
            generate_date(90, 0),
            generate_date(365, 90)
        ))

    cursor.executemany("""
        INSERT OR IGNORE INTO user_access VALUES (?,?,?,?,?,?,?,?)
    """, access_records)

    # Insert access logs
    logs = []
    for i in range(1, 2001):
        log_date = generate_date(365, 0)
        logs.append((
            i, random.randint(1, 200),
            random.choice(systems),
            random.choice(['LOGIN', 'READ', 'WRITE', 'DELETE', 'EXPORT']),
            log_date + ' ' + f'{random.randint(8,18):02d}:{random.randint(0,59):02d}:00',
            log_date,
            log_date
        ))

    cursor.executemany("""
        INSERT OR IGNORE INTO access_logs VALUES (?,?,?,?,?,?,?)
    """, logs)

    # Insert orders
    orders = []
    regions = [('North America', 'USA', 'New York'), ('Europe', 'UK', 'London'),
               ('APAC', 'Australia', 'Sydney'), ('North America', 'USA', 'Chicago'),
               ('Europe', 'Germany', 'Berlin')]
    categories = ['Software', 'Hardware', 'Services', 'Consulting', 'Training']

    for i in range(1, 1001):
        region_data = random.choice(regions)
        amount = random.uniform(100, 10000)
        orders.append((
            i, random.randint(1, 200), random.randint(1, 300),
            generate_date(365, 0), amount, amount,
            random.choice(['COMPLETED', 'PENDING', 'CANCELLED']),
            region_data[0], region_data[1], region_data[2],
            random.choice(categories),
            'CURRENT'
        ))

    cursor.executemany("""
        INSERT OR IGNORE INTO orders VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
    """, orders)

    # Insert monthly sales
    monthly = []
    base_revenue = 500000
    for i in range(1, 25):
        month_date = (datetime.now() - timedelta(days=30*i)).strftime('%Y-%m-01')
        revenue = base_revenue * (1 + random.uniform(-0.1, 0.15)) * (1 + i * 0.01)
        monthly.append((i, month_date, revenue, 'CURRENT', revenue))

    cursor.executemany("""
        INSERT OR IGNORE INTO monthly_sales VALUES (?,?,?,?,?)
    """, monthly)

    # Insert HR employees
    hr_records = []
    for i in range(1, 221):
        status = 'ACTIVE'
        term_date = None
        if i > 200:
            status = 'TERMINATED'
            term_date = generate_date(180, 30)
        hr_records.append((i, status, term_date, random.choice(departments)))

    cursor.executemany("""
        INSERT OR IGNORE INTO hr_employees VALUES (?,?,?,?)
    """, hr_records)

    conn.commit()
    print(f"\n✅ Database created: {DB_PATH}")
    print(f"   Users: {cursor.execute('SELECT COUNT(*) FROM users').fetchone()[0]}")
    print(f"   Access records: {cursor.execute('SELECT COUNT(*) FROM user_access').fetchone()[0]}")
    print(f"   Access logs: {cursor.execute('SELECT COUNT(*) FROM access_logs').fetchone()[0]}")
    print(f"   Orders: {cursor.execute('SELECT COUNT(*) FROM orders').fetchone()[0]}")

    # Run a sample validation query
    print("\n📊 Sample Query — Dormant Access Detection:")
    print("-" * 50)
    cursor.execute("""
        SELECT
            u.user_id,
            u.username,
            u.department,
            ua.system_name,
            ua.access_role,
            ua.last_access_date,
            CAST(JULIANDAY('now') - JULIANDAY(ua.last_access_date) AS INTEGER) AS days_inactive
        FROM users u
        INNER JOIN user_access ua ON u.user_id = ua.user_id
        WHERE u.is_active = 1
            AND ua.access_status = 'ACTIVE'
            AND CAST(JULIANDAY('now') - JULIANDAY(ua.last_access_date) AS INTEGER) > 90
        ORDER BY days_inactive DESC
        LIMIT 10
    """)

    rows = cursor.fetchall()
    print(f"{'User ID':<10}{'Username':<15}{'Department':<15}{'System':<15}{'Role':<15}{'Last Access':<15}{'Days Inactive':<15}")
    print("-" * 100)
    for row in rows:
        print(f"{str(row[0]):<10}{row[1]:<15}{row[2]:<15}{row[3]:<15}{row[4]:<15}{row[5]:<15}{str(row[6]):<15}")

    print(f"\n✅ Found {len(rows)} dormant access records requiring review")
    conn.close()

if __name__ == "__main__":
    setup_database()
    print("\n🎉 Setup complete! Your SQL showcase database is ready.")
    print("Open any .sql file in the queries/ folder to explore the queries.")
