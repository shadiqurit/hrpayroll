// Offline verification for Oracle APEX Page 436 - Leave Availed Report (Month-Wise / Date-Range-Wise)
// Tests the ACTUAL SQL query extracted from page_436_leave_availed_report.sql
// using Node 24's built-in node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_436_leave_availed_report.sql'), 'utf8');

// 1. Static guards matching APEX deployment limits & print safety
assert.ok(
    reportSql.length <= 28000,
    `Page 436 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target inner class (.p436), never #divToPrint, so innerHTML printing keeps borders/styles'
);
assert.ok(
    reportSql.includes('<div class="grp-hdr">'),
    'Location and Department header must render above the table header (.grp-hdr)'
);

// 2. Setup SQLite with Oracle-compatible scalar functions
const db = new DatabaseSync(':memory:');

db.function('TRUNC', { varargs: true }, (val) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    return String(val).slice(0, 10);
});
db.function('TO_CHAR', { varargs: true }, (val) => (val == null ? null : String(val)));
db.function('LEAST', { varargs: true }, (...vals) => {
    if (vals.some((v) => v == null)) return null;
    return vals.reduce((a, b) => (a < b ? a : b));
});
db.function('GREATEST', { varargs: true }, (...vals) => {
    if (vals.some((v) => v == null)) return null;
    return vals.reduce((a, b) => (a > b ? a : b));
});
db.function('DATE_DIFF_DAYS', (d1, d2) => {
    if (d1 == null || d2 == null) return null;
    const t1 = Date.parse(String(d1).slice(0, 10) + 'T00:00:00Z');
    const t2 = Date.parse(String(d2).slice(0, 10) + 'T00:00:00Z');
    return Math.round((t1 - t2) / 86400000);
});

function toSqlite(sql) {
    return sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(
            /\(LEAST\(e\.end_dt,\s*l_to_date\)\s*-\s*GREATEST\(e\.start_dt,\s*l_from_date\)\)/g,
            'DATE_DIFF_DAYS(LEAST(e.end_dt, :l_to_date), GREATEST(e.start_dt, :l_from_date))'
        )
        .replace(
            /(?<!:)\b(l_com_id|l_loc_id|l_dept_id|l_emp_id|l_from_date|l_to_date)\b/g,
            ':$1'
        );
}

function extractMainQuery(src) {
    const startMarker = 'WITH scoped_emps AS (';
    const i1 = src.indexOf(startMarker);
    assert.notEqual(i1, -1, 'Could not find start of main report SQL');
    const tail = src.slice(i1);
    const m = tail.match(/\r?\n[ \t]*\) LOOP\r?\n[ \t]*l_row_count/);
    assert.ok(m, 'Could not find end of main report SQL');
    return toSqlite(tail.slice(0, m.index));
}

const mainQuerySql = extractMainQuery(reportSql);

// 3. Create HRMS tables matching exact repository DDLs (leave_request has NO com_id!)
db.exec(`
CREATE TABLE company (
    id INTEGER PRIMARY KEY,
    code TEXT,
    name TEXT
);
CREATE TABLE branch_depo (
    id INTEGER PRIMARY KEY,
    code TEXT,
    name TEXT
);
CREATE TABLE departments (
    id INTEGER PRIMARY KEY,
    dept_name TEXT,
    com_id INTEGER
);
CREATE TABLE designations (
    id INTEGER PRIMARY KEY,
    designation TEXT
);
CREATE TABLE employees (
    id INTEGER PRIMARY KEY,
    emp_id TEXT,
    f_name TEXT,
    l_name TEXT,
    dept_id INTEGER,
    branch_id INTEGER,
    desig_id INTEGER,
    com_id INTEGER,
    status INTEGER DEFAULT 1
);
CREATE TABLE leave_types (
    lt_id INTEGER PRIMARY KEY,
    short_code TEXT,
    leave_type_name TEXT,
    com_id INTEGER
);
CREATE TABLE leave_request (
    leave_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER,
    leave_type TEXT,
    l_start_date TEXT,
    l_end_date TEXT,
    proposed_days REAL,
    leave_status TEXT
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
    com_id INTEGER
);
CREATE TABLE hr_el_legacy_event (
    source_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER,
    event_kind TEXT,
    event_date TEXT,
    end_date TEXT,
    source_days REAL,
    active_flag TEXT DEFAULT 'Y'
);
`);

// 4. Seed realistic May–Jun 2025 data matching screenshot + edge cases
db.exec(`
INSERT INTO company VALUES (1, 'IPI', 'The IBN SINA Pharmaceutical Industry PLC');
INSERT INTO company VALUES (3, 'API', 'IBN SINA API Industry Ltd.');

INSERT INTO branch_depo VALUES (10, 'HO', 'Head Office');
INSERT INTO branch_depo VALUES (11, 'FAC', 'Factory');
INSERT INTO branch_depo VALUES (30, 'API', 'API Plant');

INSERT INTO departments VALUES (100, 'Information and Communication Technology', 1);
INSERT INTO departments VALUES (101, 'Human Resource', 1);
INSERT INTO departments VALUES (300, 'Production', 3);

INSERT INTO designations VALUES (1, 'EXECUTIVE');
INSERT INTO designations VALUES (2, 'DEPUTY GENERAL MANAGER');
INSERT INTO designations VALUES (3, 'DEPUTY MANAGER');

INSERT INTO leave_types VALUES (1, 'CL', 'Casual Leave', 1);
INSERT INTO leave_types VALUES (2, 'SL', 'Sick Leave', 1);
INSERT INTO leave_types VALUES (3, 'EL', 'Earned Leave', 1);
INSERT INTO leave_types VALUES (4, 'EC', 'EL Encashment', 1);

-- Company 1, HO, ICT
INSERT INTO employees VALUES (101, 'IPI-000832', 'MD.', 'ROKONUZZAMAN', 100, 10, 1, 1, 1);
INSERT INTO employees VALUES (102, 'IPI-002760', 'KHONDOKER ZAKIR', 'HOSSAIN', 100, 10, 2, 1, 1);
INSERT INTO employees VALUES (103, 'IPI-004160', 'MD. MONIR', 'KHAN', 100, 10, 3, 1, 1);
INSERT INTO employees VALUES (104, 'IPI-009999', 'ZERO', 'LEAVE', 100, 10, 1, 1, 1);
-- Company 1, Factory, HR
INSERT INTO employees VALUES (105, 'IPI-005000', 'FACTORY', 'HR', 101, 11, 1, 1, 1);
-- Company 3, API Plant, Production (isolated)
INSERT INTO employees VALUES (301, 'API-000101', 'API', 'EMP', 300, 30, 1, 3, 1);

-- 101 (IPI-000832): 2 SL in May (linked LEAVE_REQUEST + LEAVE_CONSUMPTION)
--   + matching unlinked duplicate row -> must NOT double-count (must stay SL=2)
--   + Rejected CL (status 'R') and Pending CL (status 'P') -> must be IGNORED!
INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (1, 101, '2', '2025-05-10', '2025-05-11', 2, 'A');
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, com_id)
VALUES (NULL, 101, 2, 2, '2025-05-10', '2025-05-10', '2025-05-11', 1);
INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (2, 101, '1', '2025-05-15', '2025-05-16', 2, 'R');
INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (3, 101, '1', '2025-05-20', '2025-05-20', 1, 'P');

-- 102 (IPI-002760): 12 EL via legacy HR_EL_LEGACY_EVENT (Jun 1..12)
INSERT INTO hr_el_legacy_event (empid, event_kind, event_date, end_date, source_days, active_flag)
VALUES (102, 'LEAVE', '2025-06-01', '2025-06-12', 12, 'Y');

-- 103 (IPI-004160): matches screenshot row 3 (SL=1, CL=1, EL=0, Total=2, EL Encash=60!)
--   SL=1 via approved request in May, CL=1 via unlinked consumption in Jun, EC=60 via legacy ENCASHMENT on 2025-05-20
INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (4, 103, 'SL', '2025-05-05', '2025-05-05', 1, 'A');
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, com_id)
VALUES (NULL, 103, 1, 1, '2025-06-15', '2025-06-15', '2025-06-15', 1);
INSERT INTO hr_el_legacy_event (empid, event_kind, event_date, end_date, source_days, active_flag)
VALUES (103, 'ENCASHMENT', '2025-05-20', '2025-05-20', 60, 'Y');

-- 105 (Factory HR): Cross-boundary 5-day CL from 2025-04-29 to 2025-05-03
--   Only 3 days fall in May 2025 (May 1, 2, 3)!
INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (5, 105, '1', '2025-04-29', '2025-05-03', 5, 'A');

-- 301 (Company 3): 4 CL in May 2025 (must NEVER appear for Company 1)
INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (6, 301, '1', '2025-05-10', '2025-05-13', 4, 'A');
`);

const stmt = db.prepare(mainQuerySql);

// Test A: Date-Range mode (01-MAY-25 to 30-JUN-25), Company 1, All Locations & Departments
const rangeRows = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: null,
    l_emp_id: null,
    l_from_date: '2025-05-01',
    l_to_date: '2025-06-30',
});
assert.equal(rangeRows.length, 4, 'Should return 4 Company 1 employees with leave/encash > 0 (zero-leave 104 & Com 3 excluded)');
assert.deepEqual(
    rangeRows.map((r) => `${r.location_label}|${r.department_name}|${r.emp_code}`),
    [
        'FAC - Factory|Human Resource|IPI-005000',
        'HO - Head Office|Information and Communication Technology|IPI-000832',
        'HO - Head Office|Information and Communication Technology|IPI-002760',
        'HO - Head Office|Information and Communication Technology|IPI-004160',
    ]
);

// Verify Factory cross-boundary leave clamped to 3 days (May 1..3 out of Apr 29..May 3)
assert.equal(rangeRows[0].cl_days, 3);
assert.equal(rangeRows[0].total_leave, 3);
assert.equal(rangeRows[0].el_encash, 0);

// Verify IPI-000832: SL=2 (no double-counting with unlinked duplicate; R/P ignored)
assert.equal(rangeRows[1].sl_days, 2);
assert.equal(rangeRows[1].cl_days, 0);
assert.equal(rangeRows[1].el_days, 0);
assert.equal(rangeRows[1].total_leave, 2);
assert.equal(rangeRows[1].el_encash, 0);

// Verify IPI-002760: EL=12 from legacy event
assert.equal(rangeRows[2].el_days, 12);
assert.equal(rangeRows[2].total_leave, 12);
assert.equal(rangeRows[2].el_encash, 0);

// Verify IPI-004160: SL=1, CL=1, EL=0, Total Leave=2, EL Encash=60 (NOT added to Total Leave!)
assert.equal(rangeRows[3].sl_days, 1);
assert.equal(rangeRows[3].cl_days, 1);
assert.equal(rangeRows[3].el_days, 0);
assert.equal(rangeRows[3].total_leave, 2);
assert.equal(rangeRows[3].el_encash, 60);

// Test B: Month-wise mode (May 2025 only: 2025-05-01 .. 2025-05-31)
//   102's June EL (Jun 1..12) and 103's June CL (Jun 15) must NOT appear in May!
const mayOnly = stmt.all({
    l_com_id: 1,
    l_loc_id: 10,
    l_dept_id: 100,
    l_emp_id: null,
    l_from_date: '2025-05-01',
    l_to_date: '2025-05-31',
});
assert.equal(mayOnly.length, 2);
assert.equal(mayOnly[0].emp_code, 'IPI-000832');
assert.equal(mayOnly[1].emp_code, 'IPI-004160');
assert.equal(mayOnly[1].sl_days, 1);
assert.equal(mayOnly[1].cl_days, 0);
assert.equal(mayOnly[1].total_leave, 1);
assert.equal(mayOnly[1].el_encash, 60);

// Test C: Single Employee filter (103 only)
const singleEmp = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: null,
    l_emp_id: 103,
    l_from_date: '2025-05-01',
    l_to_date: '2025-06-30',
});
assert.equal(singleEmp.length, 1);
assert.equal(singleEmp[0].emp_code, 'IPI-004160');
assert.equal(singleEmp[0].total_leave, 2);
assert.equal(singleEmp[0].el_encash, 60);

// Test D: Company 3 isolation
const com3 = stmt.all({
    l_com_id: 3,
    l_loc_id: null,
    l_dept_id: null,
    l_emp_id: null,
    l_from_date: '2025-05-01',
    l_to_date: '2025-05-31',
});
assert.equal(com3.length, 1);
assert.equal(com3[0].emp_code, 'API-000101');
assert.equal(com3[0].cl_days, 4);

console.log(
    `PASS: Page 436 Leave Availed Report SQL verified (${reportSql.length} chars, all 4 test suites passed).`
);
