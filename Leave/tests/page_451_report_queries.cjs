// Offline verification for Oracle APEX Page 451 - Sick Leave Status for Non-Officer (Year-Wise Log)
// Tests the ACTUAL SQL query extracted from page_451_Sick_Leave_Status_for_Non-Officer.sql
// using Node's built-in node:sqlite, plus Report Dashboard Year-parameter wiring guards.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const leaveDir = path.resolve(__dirname, '..');
const repoRoot = path.resolve(leaveDir, '..');
const reportSql = fs.readFileSync(
    path.join(leaveDir, 'page_451_Sick_Leave_Status_for_Non-Officer.sql'),
    'utf8'
);
const seedSql = fs.readFileSync(
    path.join(repoRoot, 'ReportDashboard', '03_seed_reports_and_permissions.sql'),
    'utf8'
);
const schemaSql = fs.readFileSync(
    path.join(repoRoot, 'ReportDashboard', '01_report_dashboard_schema.sql'),
    'utf8'
);
const pkgSql = fs.readFileSync(
    path.join(repoRoot, 'ReportDashboard', '02_pkg_report_dashboard.sql'),
    'utf8'
);
const dashSql = fs.readFileSync(
    path.join(repoRoot, 'ReportDashboard', 'page_1000_report_dashboard.sql'),
    'utf8'
);
const dashJs = fs.readFileSync(
    path.join(repoRoot, 'ReportDashboard', 'page_1000_functions.js'),
    'utf8'
);

// 1. Static guards matching APEX deployment limits, print safety & Report Dashboard Year-only wiring
assert.ok(
    reportSql.length <= 28000,
    `Page 451 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target inner class (.p451), never #divToPrint, so innerHTML printing keeps borders/styles'
);
assert.ok(
    reportSql.includes('<div class="grp-hdr">'),
    'Department header must render above the table header (.grp-hdr)'
);
assert.ok(
    schemaSql.includes("'USE_YEAR'") && schemaSql.includes("'ITEM_YEAR'"),
    '01_report_dashboard_schema.sql must define USE_YEAR and ITEM_YEAR'
);
assert.ok(
    pkgSql.includes('p_year         IN VARCHAR2 DEFAULT NULL') &&
        pkgSql.includes('APEX_APPLICATION.G_F01(2)'),
    '02_pkg_report_dashboard.sql must accept and forward p_year via G_F01(2)'
);
assert.ok(
    seedSql.includes("p_code            => 'LV_SICK_LEAVE_NON_OFFICER'") &&
        seedSql.includes("p_use_year        => 'R'") &&
        seedSql.includes("p_item_year       => 'P451_YEAR'") &&
        seedSql.includes("p_item_department => 'P451_DEPARTMENT'"),
    '03_seed_reports_and_permissions.sql must map P451_YEAR (required) and P451_DEPARTMENT (optional)'
);
assert.ok(
    dashSql.includes('id="rdFieldY"') && dashSql.includes('id="rdYear"') && dashSql.includes('data-use-y="'),
    'page_1000_report_dashboard.sql must render single Year picker (#rdYear) and data-use-y attribute'
);
assert.ok(
    dashJs.includes("getElementById('rdYear')") && dashJs.includes("setFieldMode('rdFieldY'"),
    'page_1000_functions.js must bind and submit #rdYear'
);

// 2. Setup SQLite with Oracle-compatible scalar functions
const db = new DatabaseSync(':memory:');

db.function('TRUNC', { varargs: true }, (val) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    return String(val).slice(0, 10);
});
db.function('TO_CHAR', { varargs: true }, (val) => (val == null ? null : String(val)));
db.function('YEAR_OF', (val) => {
    if (val == null) return null;
    const y = Number(String(val).slice(0, 4));
    return Number.isNaN(y) ? null : y;
});

function toSqlite(sql) {
    return sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(
            /EXTRACT\s*\(\s*YEAR\s+FROM\s+IFNULL\s*\(\s*lc\.start_date\s*,\s*lc\.consumption_date\s*\)\s*\)/gi,
            'YEAR_OF(IFNULL(lc.start_date, lc.consumption_date))'
        )
        .replace(
            /(?<!:)\b(l_com_id|l_dept_id|l_leave_year|l_year_start|l_year_end)\b/g,
            ':$1'
        );
}

function extractMainQuery(src) {
    const startMarker = 'WITH sl_alloc AS (';
    const i1 = src.indexOf(startMarker);
    assert.notEqual(i1, -1, 'Could not find start of main report SQL');
    const tail = src.slice(i1);
    const m = tail.match(/\r?\n[ \t]*\) LOOP\r?\n[ \t]*IF l_curr_dept/);
    assert.ok(m, 'Could not find end of main report SQL');
    return toSqlite(tail.slice(0, m.index));
}

const mainQuerySql = extractMainQuery(reportSql);

// 3. Create HRMS tables matching repository DDLs
db.exec(`
CREATE TABLE departments (
    id INTEGER PRIMARY KEY,
    dept_name TEXT,
    com_id INTEGER
);
CREATE TABLE designations (
    id INTEGER PRIMARY KEY,
    designation TEXT,
    grade INTEGER,
    sl INTEGER
);
CREATE TABLE job_grades (
    id INTEGER PRIMARY KEY,
    grade_name TEXT,
    grade_code TEXT,
    grade_order INTEGER
);
CREATE TABLE t_emp_typ (
    id INTEGER PRIMARY KEY,
    etype TEXT
);
CREATE TABLE employees (
    id INTEGER PRIMARY KEY,
    emp_id TEXT,
    empno TEXT,
    f_name TEXT,
    l_name TEXT,
    emp_type TEXT,
    dept_id INTEGER,
    desig_id INTEGER,
    job_id INTEGER,
    com_id INTEGER,
    status INTEGER DEFAULT 1,
    join_date TEXT,
    sep_date TEXT
);
CREATE TABLE leave_types (
    lt_id INTEGER PRIMARY KEY,
    short_code TEXT,
    leave_type_name TEXT,
    com_id INTEGER
);
CREATE TABLE leave_allocation (
    allocation_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER,
    leave_type_id INTEGER,
    allocated_days REAL,
    allocation_year INTEGER,
    com_id INTEGER
);
CREATE TABLE leave_consumption (
    consumption_id INTEGER PRIMARY KEY AUTOINCREMENT,
    leave_id INTEGER,
    empid INTEGER,
    leave_type_id INTEGER,
    consumed_days REAL,
    consumption_date TEXT,
    start_date TEXT,
    end_date TEXT,
    consum_year INTEGER,
    com_id INTEGER
);
`);

// 4. Seed multi-year HRMS test data (2023, 2024, 2025, 2026)
db.exec(`
INSERT INTO departments VALUES (10, 'Quality Control', 1);
INSERT INTO departments VALUES (20, 'Production', 1);
INSERT INTO departments VALUES (30, 'API Production', 3);

INSERT INTO job_grades VALUES (10, 'Grade 10', 'G10', 10); -- Officer (< 15)
INSERT INTO job_grades VALUES (14, 'Grade 14', 'G14', 14); -- Officer boundary (14 < 15)
INSERT INTO job_grades VALUES (15, 'Grade 15', 'G15', 15); -- Non-Officer boundary (15 >= 15)
INSERT INTO job_grades VALUES (18, 'Grade 18', 'G18', 18); -- Non-Officer
INSERT INTO job_grades VALUES (20, 'Grade 20', 'G20', 20); -- Non-Officer

INSERT INTO designations VALUES (1, 'OFFICER', 14, 10);
INSERT INTO designations VALUES (2, 'LAB. ASSISTANT', 15, 20);
INSERT INTO designations VALUES (3, 'OPERATOR', 18, 30);
INSERT INTO designations VALUES (4, 'HELPER', NULL, 40); -- Grade falls back to EMPLOYEES.JOB_ID

INSERT INTO t_emp_typ VALUES (0, 'Reguler');
INSERT INTO t_emp_typ VALUES (1, 'Probation');
INSERT INTO t_emp_typ VALUES (2, 'Confirmed');
INSERT INTO t_emp_typ VALUES (3, 'Contractual');
INSERT INTO t_emp_typ VALUES (4, 'Casual');

INSERT INTO leave_types VALUES (1, 'CL', 'Casual Leave', 1);
INSERT INTO leave_types VALUES (2, 'SL', 'Sick Leave', 1);
INSERT INTO leave_types VALUES (3, 'EL', 'Earned Leave', 1);
INSERT INTO leave_types VALUES (12, 'SL', 'Sick Leave (Com 3)', 3);

-- Company 1, Quality Control (dept 10):
--   101: Non-Officer (Grade 15 via desig), Confirmed, active since 2022
INSERT INTO employees VALUES (101, 'IPI-007514', 'OLD-101', 'ABDUL AHAD', 'BHUYIA', '2', 10, 2, NULL, 1, 1, '2022-01-01', NULL);
--   102: Officer (Grade 14 via desig) -> MUST ALWAYS BE EXCLUDED
INSERT INTO employees VALUES (102, 'IPI-001001', 'OLD-102', 'MD. OFFICER', 'KHAN', '2', 10, 1, NULL, 1, 1, '2020-01-01', NULL);
--   103: Non-Officer (Grade 20 via e.job_id fallback), Probation, joined 2025-03-01
INSERT INTO employees VALUES (103, 'IPI-008001', NULL, 'KARIM', 'MIA', '1', 10, 4, 20, 1, 1, '2025-03-01', NULL);
--   104: Non-Officer (Grade 15), SEPARATED in 2023 (status=0) WITH 2023 SL log -> MUST appear in 2023 log, NOT in 2025
INSERT INTO employees VALUES (104, 'IPI-008002', 'OLD-104', 'PAST', 'EMPLOYEE', '2', 10, 2, NULL, 1, 0, '2021-01-01', '2023-09-30');
--   105: Non-Officer (Grade 15), joined in 2026 -> EXCLUDED in 2025, INCLUDED in 2026
INSERT INTO employees VALUES (105, 'IPI-008003', NULL, 'NEW', 'JOINER', '1', 10, 2, NULL, 1, 1, '2026-02-01', NULL);

-- Company 1, Production (dept 20):
--   201: Non-Officer (Grade 18), Contractual, over-taken SL in 2025 + legacy NULL consum_year
INSERT INTO employees VALUES (201, 'IPI-007600', 'OLD-201', 'RAHIM', 'UDDIN', '3', 20, 3, NULL, 1, 1, '2023-06-01', NULL);

-- Company 3, API Production (dept 30): isolated from Company 1
INSERT INTO employees VALUES (301, 'API-000101', 'A-01', 'API', 'OPERATOR', '2', 30, 3, NULL, 3, 1, '2024-01-01', NULL);

-- Multi-year Allocations (2023, 2024, 2025, 2026)
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (101, 2, 14, 2023, 1);
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (104, 2, 14, 2023, 1);
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (101, 2, 14, 2024, 1);
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (101, 2, 14, 2025, 1);
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (101, 1, 10, 2025, 1); -- CL ignored
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (102, 2, 14, 2025, 1);
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (201, 2, 14, 2025, 1);
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (301, 12, 14, 2025, 3);
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, com_id) VALUES (105, 2, 13, 2026, 1);

-- Multi-year Consumptions
-- 2023: 104 (separated later) took 5 SL; 101 took 1 SL
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (10, 104, 2, 5, '2023-05-10', '2023-05-10', '2023-05-14', 2023, 1);
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (11, 101, 2, 1, '2023-08-01', '2023-08-01', '2023-08-01', 2023, 1);

-- 2024: 101 took 6 SL
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (4, 101, 2, 6, '2024-06-01', '2024-06-01', '2024-06-06', 2024, 1);

-- 2025: 101 took 2 + 3 = 5 SL (+ 4 CL ignored); 201 took 10 + 6 (legacy NULL consum_year) = 16 SL => Available -2
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (1, 101, 2, 2, '2025-02-10', '2025-02-10', '2025-02-11', 2025, 1);
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (2, 101, 2, 3, '2025-11-02', '2025-11-02', '2025-11-04', 2025, 1);
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (3, 101, 1, 4, '2025-03-01', '2025-03-01', '2025-03-04', 2025, 1);
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (5, 201, 2, 10, '2025-01-10', '2025-01-10', '2025-01-19', 2025, 1);
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (NULL, 201, 2, 6, '2025-04-05', '2025-04-01', '2025-04-06', NULL, 1);

-- Company 3 in 2025
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id)
VALUES (6, 301, 12, 4, '2025-05-01', '2025-05-01', '2025-05-04', 2025, 3);
`);

const stmt = db.prepare(mainQuerySql);

// Test A: Year 2025, All Departments (Company 1)
const yr2025 = stmt.all({
    l_com_id: 1,
    l_dept_id: null,
    l_leave_year: 2025,
    l_year_start: '2025-01-01',
    l_year_end: '2025-12-31',
});
assert.equal(yr2025.length, 3, '2025 should include 201, 101, 103 (excluding Officer 102, 2023-separated 104, 2026-joiner 105, Com 3)');
assert.deepEqual(
    yr2025.map((r) => `${r.department_name}|${r.emp_code}`),
    ['Production|IPI-007600', 'Quality Control|IPI-007514', 'Quality Control|IPI-008001']
);
assert.equal(yr2025[0].sl_acquired, 14);
assert.equal(yr2025[0].sl_taken, 16);
assert.equal(yr2025[0].sl_available, -2);
assert.equal(yr2025[1].sl_acquired, 14);
assert.equal(yr2025[1].sl_taken, 5);
assert.equal(yr2025[1].sl_available, 9);
assert.equal(yr2025[2].sl_acquired, 0);
assert.equal(yr2025[2].sl_taken, 0);
assert.equal(yr2025[2].sl_available, 0);

// Test B: Historical Year 2023 Log (Quality Control) -> MUST preserve separated employee 104's 2023 SL log!
const yr2023 = stmt.all({
    l_com_id: 1,
    l_dept_id: 10,
    l_leave_year: 2023,
    l_year_start: '2023-01-01',
    l_year_end: '2023-12-31',
});
assert.deepEqual(yr2023.map((r) => r.emp_code), ['IPI-007514', 'IPI-008002']);
assert.equal(yr2023[0].sl_acquired, 14);
assert.equal(yr2023[0].sl_taken, 1);
assert.equal(yr2023[0].sl_available, 13);
assert.equal(yr2023[1].emp_status_label, 'Confirmed (Inactive)');
assert.equal(yr2023[1].sl_acquired, 14);
assert.equal(yr2023[1].sl_taken, 5);
assert.equal(yr2023[1].sl_available, 9);

// Test C: Historical Year 2024 Log (Quality Control) -> 104 excluded (no 2024 log), 101 shows 2024 balance (14 - 6 = 8)
const yr2024 = stmt.all({
    l_com_id: 1,
    l_dept_id: 10,
    l_leave_year: 2024,
    l_year_start: '2024-01-01',
    l_year_end: '2024-12-31',
});
assert.equal(yr2024.length, 1);
assert.equal(yr2024[0].emp_code, 'IPI-007514');
assert.equal(yr2024[0].sl_acquired, 14);
assert.equal(yr2024[0].sl_taken, 6);
assert.equal(yr2024[0].sl_available, 8);

// Test D: Year 2026 (Quality Control) -> 2026 joiner 105 included with 13/0/13
const yr2026 = stmt.all({
    l_com_id: 1,
    l_dept_id: 10,
    l_leave_year: 2026,
    l_year_start: '2026-01-01',
    l_year_end: '2026-12-31',
});
assert.deepEqual(yr2026.map((r) => r.emp_code), ['IPI-007514', 'IPI-008001', 'IPI-008003']);
assert.equal(yr2026[2].sl_acquired, 13);
assert.equal(yr2026[2].sl_taken, 0);
assert.equal(yr2026[2].sl_available, 13);

// Test E: Company 3 isolation
const com3 = stmt.all({
    l_com_id: 3,
    l_dept_id: null,
    l_leave_year: 2025,
    l_year_start: '2025-01-01',
    l_year_end: '2025-12-31',
});
assert.equal(com3.length, 1);
assert.equal(com3[0].emp_code, 'API-000101');
assert.equal(com3[0].sl_acquired, 14);
assert.equal(com3[0].sl_taken, 4);
assert.equal(com3[0].sl_available, 10);

console.log(
    `PASS: Page 451 Year-Only Sick Leave Status & Report Dashboard wiring verified (${reportSql.length} chars, all 5 test suites passed).`
);
