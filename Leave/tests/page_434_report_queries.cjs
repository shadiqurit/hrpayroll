// Offline verification for Page 434 Employee Wise Leave Information (Yearly Summary)
// SQL queries using Node 24's node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_434_leave_avail_summary_report.sql'), 'utf8');

const db = new DatabaseSync(':memory:');

const MONTHS_UPPER = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
db.function('TRUNC', { varargs: true }, (val, fmt) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    const s = String(val).slice(0, 10);
    if (fmt === 'MM') return s.slice(0, 7) + '-01';
    if (fmt === 'YYYY') return s.slice(0, 4) + '-01-01';
    return s;
});
db.function('TO_CHAR', { varargs: true }, (val, fmt) => {
    if (val == null) return null;
    if (!fmt) return String(val);
    const s = String(val).slice(0, 10);
    const [y, m, d] = s.split('-');
    if (fmt === 'DD-MON-RR') return `${d}-${MONTHS_UPPER[Number(m) - 1]}-${y.slice(2)}`;
    return String(val);
});
db.function('EXTRACT_YEAR', val => (val == null ? null : Number(String(val).slice(0, 4))));

function toSqlite(sql) {
    return sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/EXTRACT\s*\(\s*YEAR\s+FROM\s+([^)]+)\)/gi, 'EXTRACT_YEAR($1)')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(/(?<!:)\b(l_emp_id|l_from_year|l_to_year)\b/g, ':$1');
}

function extractFrom(src, regex) {
    const m = src.match(regex);
    assert.ok(m, `Failed to extract SQL matching ${regex}`);
    return toSqlite(m[1]);
}

db.exec(`
CREATE TABLE company (
    id INTEGER PRIMARY KEY,
    code TEXT,
    name TEXT
);
CREATE TABLE employees (
    id INTEGER PRIMARY KEY,
    emp_id TEXT,
    f_name TEXT,
    l_name TEXT,
    join_date TEXT,
    com_id INTEGER,
    status INTEGER DEFAULT 1
);
CREATE TABLE v_emp (
    emp_id INTEGER PRIMARY KEY,
    ipi TEXT,
    fullname TEXT,
    designation TEXT,
    department TEXT,
    join_date TEXT
);
CREATE TABLE leave_types (
    lt_id INTEGER PRIMARY KEY,
    short_code TEXT,
    leave_type_name TEXT,
    com_id INTEGER,
    active_flag TEXT DEFAULT 'Y'
);
CREATE TABLE leave_request (
    leave_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    leave_type TEXT NOT NULL,
    l_start_date TEXT NOT NULL,
    l_end_date TEXT NOT NULL,
    proposed_days REAL NOT NULL,
    leave_status TEXT DEFAULT 'P',
    request_status TEXT DEFAULT 'D'
);
CREATE TABLE leave_consumption (
    consumption_id INTEGER PRIMARY KEY AUTOINCREMENT,
    leave_id INTEGER,
    empid INTEGER NOT NULL,
    leave_type_id INTEGER NOT NULL,
    consumed_days REAL NOT NULL,
    consumption_date TEXT,
    start_date TEXT,
    end_date TEXT,
    consum_year INTEGER,
    com_id INTEGER
);
CREATE TABLE leave_for_late (
    lfl_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    deduct_month INTEGER NOT NULL,
    deduct_year INTEGER NOT NULL,
    leave_type TEXT NOT NULL,
    deduct_days REAL NOT NULL,
    status TEXT DEFAULT 'POSTED'
);
`);

db.exec(`
INSERT INTO company VALUES
  (1, 'PHARMA', 'Pharma'),
  (2, 'API',    NULL);

INSERT INTO leave_types VALUES
  (1, 'EL', 'Earned Leave', NULL, 'Y'),
  (2, 'CL', 'Casual Leave', NULL, 'Y'),
  (3, 'SL', 'Sick Leave',   NULL, 'Y'),
  (4, 'RL', 'Recreation Leave', NULL, 'Y'),
  (5, 'EC', 'EL Encashment', NULL, 'Y');

-- Emp 9129: Exact screenshot fixture (IPI-009129, MD. SHADIQUR RAHMAN)
-- 2026: CL=6 (approved req + linked consumption), EL=2 (approved req + legacy unlinked dup),
--       SL=4 (approved req using short code 'SL'), plus excluded Draft/Rejected/EC/Late rows
-- 2025: CL=2 (unlinked consumption), SL=8 (unlinked consumption)
INSERT INTO employees VALUES (9129, 'IPI-009129', 'MD. SHADIQUR', 'RAHMAN', '2024-04-30', 1, 1);
INSERT INTO v_emp VALUES (9129, 'IPI-009129', 'MD. SHADIQUR RAHMAN', 'SENIOR EXECUTIVE', 'Information and Communication Technology', '2024-04-30');

INSERT INTO leave_request(leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status, request_status) VALUES
  (101, 9129, '2',  '2026-07-02', '2026-07-07', 6, 'A', 'A'), -- CL 6 approved (numeric LT_ID + linked consumption)
  (102, 9129, '1',  '2026-01-18', '2026-01-19', 2, 'A', 'A'), -- EL 2 approved (legacy unlinked matching consumption)
  (103, 9129, 'SL', '2026-05-07', '2026-05-10', 4, 'A', 'A'), -- SL 4 approved (short code, no consumption row)
  (104, 9129, '2',  '2026-08-01', '2026-08-02', 2, 'D', 'D'), -- Draft -> MUST be excluded
  (105, 9129, '3',  '2026-09-01', '2026-09-03', 3, 'R', 'F'), -- Rejected -> MUST be excluded
  (106, 9129, '5',  '2026-10-01', '2026-10-10', 10, 'A', 'A'); -- EC encashment -> MUST be excluded

INSERT INTO leave_consumption(leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id) VALUES
  (101,  9129, 2, 6, '2026-07-02', '2026-07-02', '2026-07-07', 2026, 1), -- Linked to req 101 (no double count)
  (NULL, 9129, 1, 2, '2026-01-18', '2026-01-18', '2026-01-19', 2026, 1), -- Unlinked duplicate of req 102 (no double count)
  (NULL, 9129, 5, 5, '2025-12-15', '2025-12-15', '2025-12-19', 2025, 1), -- Unlinked EC -> MUST be excluded
  (NULL, 9129, 2, 2, '2025-03-10', '2025-03-10', '2025-03-11', 2025, 1), -- Legacy 2025 CL=2
  (NULL, 9129, 3, 8, '2025-08-01', '2025-08-01', '2025-08-08', 2025, 1); -- Legacy 2025 SL=8

INSERT INTO leave_for_late(empid, deduct_month, deduct_year, leave_type, deduct_days, status) VALUES
  (9129, 202607, 2026, 'CL', 1, 'POSTED'),
  (9129, 202608, 2026, 'CL', 1, 'POSTED'),
  (9129, 202611, 2026, 'CL', 1, 'POSTED');

-- Emp 5002: Mixed Pending ('P', 'F'), Approved ('A'), half-days, fallback to COMPANY.CODE
INSERT INTO employees VALUES (5002, 'IPI-005002', 'PENDING', 'TESTER', '2025-01-15', 2, 1);
INSERT INTO v_emp VALUES (5002, 'IPI-005002', 'PENDING TESTER', 'OFFICER', 'Operations', '2025-01-15');

INSERT INTO leave_request(leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status, request_status) VALUES
  (201, 5002, '2', '2026-02-01', '2026-02-02', 2,   'A', 'A'), -- CL 2 approved
  (202, 5002, '2', '2026-03-05', '2026-03-05', 0.5, 'F', 'F'), -- CL 0.5 pending (Forwarded)
  (203, 5002, '2', '2026-04-10', '2026-04-10', 1,   'P', 'D'), -- CL 1 pending (Pending)
  (204, 5002, '3', '2026-06-01', '2026-06-02', 2,   'F', 'F'), -- SL 2 pending only
  (205, 5002, '1', '2025-11-10', '2025-11-12', 3,   'A', 'A'); -- EL 3 approved in 2025

-- Emp 5003: No leave records at all
INSERT INTO employees VALUES (5003, 'IPI-005003', 'EMPTY', 'USER', '2026-01-01', 1, 1);
INSERT INTO v_emp VALUES (5003, 'IPI-005003', 'EMPTY USER', 'EXECUTIVE', 'HR', '2026-01-01');
`);

// Extract actual SQL queries directly from page_434_leave_avail_summary_report.sql
const qEmp = extractFrom(
    reportSql,
    /FOR e IN \(\s*(SELECT v\.emp_id[\s\S]*?WHERE v\.emp_id = l_emp_id)\s*\) LOOP/
);
const qSummary = extractFrom(
    reportSql,
    /FOR r IN \(\s*(WITH req_rows AS \([\s\S]*?ORDER BY leave_year DESC, leave_type_code ASC)\s*\) LOOP/
);

function runPage434(empId, fromYear = null, toYear = null) {
    const emp = db.prepare(qEmp).get({ l_emp_id: empId });
    const rows = db.prepare(qSummary).all({
        l_emp_id: empId,
        l_from_year: fromYear,
        l_to_year: toYear,
    }).map(r => ({ ...r }));
    const totals = rows.reduce(
        (acc, r) => ({
            applied: acc.applied + r.applied_days,
            pending: acc.pending + r.pending_days,
            approved: acc.approved + r.approved_days,
        }),
        { applied: 0, pending: 0, approved: 0 }
    );
    return { emp: emp ? { ...emp } : null, rows, totals };
}

// 1. Verify Emp 9129 exact screenshot numbers & header fields
const r9129 = runPage434(9129);
assert.deepEqual(r9129.emp, {
    emp_id: 9129,
    ipi: 'IPI-009129',
    fullname: 'MD. SHADIQUR RAHMAN',
    designation: 'SENIOR EXECUTIVE',
    department: 'Information and Communication Technology',
    unit_name: 'Pharma',
    join_date: '2024-04-30',
});
assert.deepEqual(r9129.rows, [
    { leave_year: 2026, leave_type_code: 'CL', applied_days: 6, pending_days: 0, approved_days: 6, year_row_count: 3, year_row_num: 1 },
    { leave_year: 2026, leave_type_code: 'EL', applied_days: 2, pending_days: 0, approved_days: 2, year_row_count: 3, year_row_num: 2 },
    { leave_year: 2026, leave_type_code: 'SL', applied_days: 4, pending_days: 0, approved_days: 4, year_row_count: 3, year_row_num: 3 },
    { leave_year: 2025, leave_type_code: 'CL', applied_days: 2, pending_days: 0, approved_days: 2, year_row_count: 2, year_row_num: 1 },
    { leave_year: 2025, leave_type_code: 'SL', applied_days: 8, pending_days: 0, approved_days: 8, year_row_count: 2, year_row_num: 2 },
]);
assert.deepEqual(r9129.totals, { applied: 22, pending: 0, approved: 22 });

// 2. Verify Year range filters on Emp 9129
const r9129Only2026 = runPage434(9129, 2026, 2026);
assert.equal(r9129Only2026.rows.length, 3);
assert.deepEqual(r9129Only2026.totals, { applied: 12, pending: 0, approved: 12 });

const r9129UpTo2025 = runPage434(9129, null, 2025);
assert.equal(r9129UpTo2025.rows.length, 2);
assert.deepEqual(r9129UpTo2025.totals, { applied: 10, pending: 0, approved: 10 });

// 3. Verify Emp 5002 mixed Pending ('P', 'F') + Approved ('A') + half-days + COMPANY.CODE fallback
const r5002 = runPage434(5002);
assert.equal(r5002.emp.unit_name, 'API');
assert.deepEqual(r5002.rows, [
    { leave_year: 2026, leave_type_code: 'CL', applied_days: 3.5, pending_days: 1.5, approved_days: 2, year_row_count: 2, year_row_num: 1 },
    { leave_year: 2026, leave_type_code: 'SL', applied_days: 2,   pending_days: 2,   approved_days: 0, year_row_count: 2, year_row_num: 2 },
    { leave_year: 2025, leave_type_code: 'EL', applied_days: 3,   pending_days: 0,   approved_days: 3, year_row_count: 1, year_row_num: 1 },
]);
assert.deepEqual(r5002.totals, { applied: 8.5, pending: 3.5, approved: 5 });

// 4. Verify Emp 5003 empty state
const r5003 = runPage434(5003);
assert.equal(r5003.rows.length, 0);
assert.deepEqual(r5003.totals, { applied: 0, pending: 0, approved: 0 });

console.log('PASS: All Page 434 Leave Avail Yearly Summary SQL checks passed.');
