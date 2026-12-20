// Offline verification for Oracle APEX Page 435 - Monthly Attendance Summary (Location Wise)
// Tests the ACTUAL SQL query extracted from page_435_monthly_attendance_summary.sql
// using Node 24's built-in node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_435_monthly_attendance_summary.sql'), 'utf8');

// 1. Static guards matching APEX deployment limits & print safety
assert.ok(
    reportSql.length <= 30000,
    `Page 435 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target inner class (.p435), never #divToPrint, so innerHTML printing keeps borders/styles'
);
assert.ok(
    reportSql.includes('@page') && reportSql.includes('landscape'),
    'Print stylesheet must specify A4 landscape for the 14-column summary table'
);

// 2. Setup SQLite with Oracle-compatible scalar functions
const db = new DatabaseSync(':memory:');

db.function('TRUNC', { varargs: true }, (val) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    return String(val).slice(0, 10);
});
db.function('TO_NUMBER', (val) => (val == null ? null : Number(val)));
db.function('TO_CHAR', { varargs: true }, (val) => (val == null ? null : String(val)));
db.function('REGEXP_LIKE', (str, pattern) => {
    if (str == null) return 0;
    return new RegExp(pattern).test(String(str)) ? 1 : 0;
});
db.function('REGEXP_SUBSTR', (str, pattern) => {
    if (str == null) return null;
    const m = String(str).match(new RegExp(pattern));
    return m ? m[0] : null;
});

function toSqlite(sql) {
    return sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/l_month_end\s*\+\s*1/g, "date(:l_month_end, '+1 day')")
        .replace(/REGEXP_LIKE\s*\(([^,]+),\s*('[^']+')\)/gi, 'REGEXP_LIKE($1, $2) = 1')
        .replace(
            /(?<!:)\b(l_com_id|l_loc_id|l_dept_id|l_month_start|l_month_end)\b/g,
            ':$1'
        );
}

function extractMainQuery(src) {
    const startMarker = 'WITH scoped_emps AS (';
    const endMarker = '\n    ) LOOP\n        l_row_count';
    const i1 = src.indexOf(startMarker);
    assert.notEqual(i1, -1, 'Could not find start of main report SQL');
    const i2 = src.indexOf(endMarker, i1);
    assert.notEqual(i2, -1, 'Could not find end of main report SQL');
    return toSqlite(src.slice(i1, i2));
}

const mainQuerySql = extractMainQuery(reportSql);

// 3. Create HRMS tables matching repository DDL + supplied TOUR_REQ DDL
db.exec(`
CREATE TABLE company (
    id INTEGER PRIMARY KEY,
    code TEXT,
    name TEXT
);
CREATE TABLE branch_depo (
    id INTEGER PRIMARY KEY,
    code TEXT,
    name TEXT,
    address TEXT,
    contact_person INTEGER,
    phone TEXT,
    email TEXT,
    is_depo INTEGER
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
CREATE TABLE attendance_details (
    attendance_id INTEGER PRIMARY KEY AUTOINCREMENT,
    emp_id INTEGER,
    attendance_date TEXT,
    status TEXT,
    late_in TEXT,
    early_out TEXT,
    remarks TEXT,
    com_id INTEGER,
    weekend INTEGER DEFAULT 0,
    holiday INTEGER DEFAULT 0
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
CREATE TABLE tour_req (
    tour_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    applied_date TEXT,
    t_start_date TEXT NOT NULL,
    t_end_date TEXT NOT NULL,
    proposed_days REAL NOT NULL,
    tour_purpose TEXT NOT NULL,
    tour_address TEXT NOT NULL,
    tour_status TEXT DEFAULT 'p',
    com_id INTEGER
);
CREATE TABLE short_leave_tour_req (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    com_id INTEGER NOT NULL,
    req_category TEXT NOT NULL,
    req_date TEXT NOT NULL,
    status TEXT NOT NULL
);
`);

// 4. Seed realistic November 2026 data (30 days: 8 Fri/Sat weekends + 22 working days)
db.exec(`
INSERT INTO company VALUES (1, 'IPI', 'The IBN SINA Pharmaceutical Industry PLC');
INSERT INTO company VALUES (3, 'API', 'IBN SINA API Industry Ltd.');

INSERT INTO branch_depo (id, code, name, is_depo) VALUES (10, 'HDO', 'Head Office', 0);
INSERT INTO branch_depo (id, code, name, is_depo) VALUES (11, 'FAC', 'Factory', 0);
INSERT INTO branch_depo (id, code, name, is_depo) VALUES (30, 'API', 'API Plant', 0);

INSERT INTO departments VALUES (100, 'Market Survey', 1);
INSERT INTO departments VALUES (101, 'HRD', 1);
INSERT INTO departments VALUES (300, 'Production', 3);

INSERT INTO designations VALUES (1, 'MANAGER');
INSERT INTO designations VALUES (2, 'ASSISTANT MANAGER');
INSERT INTO designations VALUES (3, 'SENIOR OFFICER');

-- Company 1, HDO, Market Survey
INSERT INTO employees VALUES (1001, 'IPI-001333', 'MD. SAIFUL', 'ISLAM', 100, 10, 2, 1, 1);
INSERT INTO employees VALUES (1002, 'IPI-006211', 'MD. HASANUR', 'RAHMAN', 100, 10, 3, 1, 1);
-- Company 1, Factory, HRD
INSERT INTO employees VALUES (1003, 'IPI-002001', 'FACTORY', 'EMP', 101, 11, 1, 1, 1);
-- Company 3, API Plant, Production (must never appear for Company 1)
INSERT INTO employees VALUES (3001, 'API-000101', 'API', 'WORKER', 300, 30, 1, 3, 1);

INSERT INTO leave_types VALUES (1, 'CL', 'Casual Leave', 1);
INSERT INTO leave_types VALUES (2, 'SL', 'Sick Leave', 1);
INSERT INTO leave_types VALUES (3, 'EC', 'EL Encashment', 1);
`);

const insAtt = db.prepare(`
    INSERT INTO attendance_details (emp_id, attendance_date, status, late_in, early_out, remarks, com_id, weekend, holiday)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
`);

// Helper: Nov 2026 weekends (Fri/Sat): 6,7,13,14,20,21,27,28 -> 8 weekend days, 22 working days
const WEEKENDS = new Set([6, 7, 13, 14, 20, 21, 27, 28]);
const dStr = (day) => `2026-11-${String(day).padStart(2, '0')}`;

// Employee 1001 (IPI-001333): match screenshot row 6!
// Present=17, Late IN=1, Early Out=2, Absent=1, Leave=1, Tour=3, Holiday=8, Total=30, SLeave=0, STour=1
// Also add duplicate shift on day 1 (should still count as 1 Present day!)
// Working days absent in ATT_DETAILS:
//   - day 18: covered by approved Leave (CL) -> Leave=1
//   - days 19, 22, 23 (plus weekend 20,21 inside range 19..23!) -> Tour=3 (weekends stay Holiday!)
//   - day 24: not covered -> Absent=1
//   - remaining 17 working days -> Present=17
//   - Late IN on day 2 ('18') -> Late IN=1
//   - Early Out on day 3 ('0:25') and day 4 ('15') -> Early Out=2
//   - Unapproved pending tour on day 24 ('p') must NOT excuse Absent!
//   - Approved EC (EL Encashment) on day 24 must NOT count as Leave!
for (let day = 1; day <= 30; day++) {
    if (WEEKENDS.has(day)) {
        insAtt.run(1001, dStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
    } else if ([18, 19, 22, 23, 24].includes(day)) {
        insAtt.run(1001, dStr(day), 'A', '0', '0', 'Absent', 1, 0, 0);
    } else {
        const late = day === 2 ? '18' : '0';
        const early = day === 3 ? '0:25' : day === 4 ? '15' : '0';
        insAtt.run(1001, dStr(day), 'P', late, early, null, 1, 0, 0);
    }
}
// Duplicate shift row on Nov 1 for 1001: must NOT bump Total Days to 31
insAtt.run(1001, '2026-11-01', 'P', '0', '0', null, 1, 0, 0);

// Employee 1002 (IPI-006211): match screenshot row 9 (0 Present, 22 Absent, 8 Holiday, 30 Total)
for (let day = 1; day <= 30; day++) {
    if (WEEKENDS.has(day)) {
        insAtt.run(1002, dStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
    } else {
        insAtt.run(1002, dStr(day), 'A', '0', '0', 'Absent', 1, 0, 0);
    }
}

// Employee 1003 (Factory):
// - Cross-month leave: Oct 30 to Nov 2 (Nov 1 & 2 are working -> 2 Leave days, Oct days ignored)
// - Worked on Weekly Holiday Nov 6 ('P', remarks='Weekly Holiday', late_in='20'): counts as Present, NOT Holiday, NOT Late IN!
// - Remaining 20 working days Present, 7 remaining Holidays -> Present=21, Holiday=7, Leave=2, Total=30
// - Unlinked LEAVE_CONSUMPTION on Nov 9 (actually day 9 is Present -> Present wins, no double count!)
// - Unlinked LEAVE_CONSUMPTION on Nov 10 (Absent in ATT -> becomes Leave!) -> wait let's keep day 10 Absent so Leave=3, Present=20, Holiday=7, Total=30!
for (let day = 1; day <= 30; day++) {
    if (day === 6) {
        insAtt.run(1003, dStr(day), 'P', '20', '10', 'Weekly Holiday', 1, 1, 0);
    } else if (WEEKENDS.has(day)) {
        insAtt.run(1003, dStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
    } else if ([1, 2, 10].includes(day)) {
        insAtt.run(1003, dStr(day), 'A', '0', '0', 'Absent', 1, 0, 0);
    } else {
        insAtt.run(1003, dStr(day), 'P', '0', '0', null, 1, 0, 0);
    }
}

// Employee 3001 (Company 3): 10 days present in Nov 2026
for (let day = 1; day <= 10; day++) {
    insAtt.run(3001, dStr(day), 'P', '0', '0', null, 3, 0, 0);
}

// Leave, Tour, Short Leave & Short Tour seed data
db.exec(`
-- 1001: 1 approved leave day on Nov 18 (numeric LT_ID '1' = CL)
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (1001, '1', '2026-11-18', '2026-11-18', 1, 'A');

-- 1001: Approved EC on Nov 24 must be IGNORED (not leave)
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (1001, '3', '2026-11-24', '2026-11-24', 1, 'A');

-- 1001: Approved tour spanning Nov 19..23 (includes weekend 20,21; lowercase 'a' to test case-insensitivity)
INSERT INTO tour_req (empid, t_start_date, t_end_date, proposed_days, tour_purpose, tour_address, tour_status, com_id)
VALUES (1001, '2026-11-19', '2026-11-23', 5, 'Market Visit', 'Chattogram', 'a', 1);

-- 1001: Pending tour on Nov 24 ('p') must NOT count as tour
INSERT INTO tour_req (empid, t_start_date, t_end_date, proposed_days, tour_purpose, tour_address, tour_status, com_id)
VALUES (1001, '2026-11-24', '2026-11-24', 1, 'Pending Visit', 'Sylhet', 'p', 1);

-- 1001: 1 approved SHORT_TOUR in Nov + 1 rejected SHORT_LEAVE (ignored) + 1 approved SHORT_LEAVE in Dec (ignored)
INSERT INTO short_leave_tour_req (empid, com_id, req_category, req_date, status)
VALUES (1001, 1, 'SHORT_TOUR', '2026-11-12', 'A');
INSERT INTO short_leave_tour_req (empid, com_id, req_category, req_date, status)
VALUES (1001, 1, 'SHORT_LEAVE', '2026-11-15', 'R');
INSERT INTO short_leave_tour_req (empid, com_id, req_category, req_date, status)
VALUES (1001, 1, 'SHORT_LEAVE', '2026-12-01', 'A');

-- 1003 (Factory): cross-month leave Oct 30..Nov 2 + unlinked leave_consumption on Nov 10 + 2 approved short leaves
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (1003, 'CL', '2026-10-30', '2026-11-02', 4, 'A');
INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, com_id)
VALUES (NULL, 1003, 2, 1, '2026-11-10', '2026-11-10', '2026-11-10', 1);
INSERT INTO short_leave_tour_req (empid, com_id, req_category, req_date, status)
VALUES (1003, 1, 'SHORT_LEAVE', '2026-11-05', 'A');
INSERT INTO short_leave_tour_req (empid, com_id, req_category, req_date, status)
VALUES (1003, 1, 'SHORT_LEAVE', '2026-11-16', 'A');
`);

const stmt = db.prepare(mainQuerySql);

// Test A: Company 1, All Locations, All Departments -> 3 employees, Company 3 isolated out!
const allCom1 = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: null,
    l_month_start: '2026-11-01',
    l_month_end: '2026-11-30',
});
assert.equal(allCom1.length, 3, 'Company 1 should see only its 3 employees (Company 3 isolated)');
// Ordered by location_label (FAC - Factory, HDO - Head Office), dept, emp_code
assert.deepEqual(
    allCom1.map((r) => `${r.location_code}|${r.location_label}|${r.department_name}|${r.emp_code}`),
    [
        'FAC|FAC - Factory|HRD|IPI-002001',
        'HDO|HDO - Head Office|Market Survey|IPI-001333',
        'HDO|HDO - Head Office|Market Survey|IPI-006211',
    ]
);

// Verify Factory employee (1003): Present=20, Late=0 (holiday punch excluded), Early=0, Absent=0, Leave=3, Tour=0, Holiday=7, Total=30, SLeave=2, STour=0
const r1003 = allCom1[0];
assert.equal(r1003.present_days, 20);
assert.equal(r1003.late_in_days, 0);
assert.equal(r1003.early_out_days, 0);
assert.equal(r1003.absent_days, 0);
assert.equal(r1003.leave_days, 3);
assert.equal(r1003.tour_days, 0);
assert.equal(r1003.holiday_days, 7);
assert.equal(r1003.total_days, 30);
assert.equal(r1003.sleave_cnt, 2);
assert.equal(r1003.stour_cnt, 0);
assert.equal(
    r1003.present_days + r1003.absent_days + r1003.leave_days + r1003.tour_days + r1003.holiday_days,
    r1003.total_days
);

// Verify HDO employee 1001 (IPI-001333): matches screenshot row 6 exactly!
const r1001 = allCom1[1];
assert.equal(r1001.present_days, 17);
assert.equal(r1001.late_in_days, 1);
assert.equal(r1001.early_out_days, 2);
assert.equal(r1001.absent_days, 1);
assert.equal(r1001.leave_days, 1);
assert.equal(r1001.tour_days, 3);
assert.equal(r1001.holiday_days, 8);
assert.equal(r1001.total_days, 30);
assert.equal(r1001.sleave_cnt, 0);
assert.equal(r1001.stour_cnt, 1);
assert.equal(
    r1001.present_days + r1001.absent_days + r1001.leave_days + r1001.tour_days + r1001.holiday_days,
    r1001.total_days
);

// Verify HDO employee 1002 (IPI-006211): matches screenshot row 9 exactly!
const r1002 = allCom1[2];
assert.equal(r1002.present_days, 0);
assert.equal(r1002.absent_days, 22);
assert.equal(r1002.leave_days, 0);
assert.equal(r1002.tour_days, 0);
assert.equal(r1002.holiday_days, 8);
assert.equal(r1002.total_days, 30);
assert.equal(r1002.sleave_cnt, 0);
assert.equal(r1002.stour_cnt, 0);

// Test B: Location filter (HDO = 10 only)
const hdoOnly = stmt.all({
    l_com_id: 1,
    l_loc_id: 10,
    l_dept_id: null,
    l_month_start: '2026-11-01',
    l_month_end: '2026-11-30',
});
assert.equal(hdoOnly.length, 2);
assert.ok(hdoOnly.every((r) => r.location_code === 'HDO' && r.location_label === 'HDO - Head Office'));

// Test C: Department filter (HRD = 101 only)
const hrdOnly = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: 101,
    l_month_start: '2026-11-01',
    l_month_end: '2026-11-30',
});
assert.equal(hrdOnly.length, 1);
assert.equal(hrdOnly[0].emp_code, 'IPI-002001');

// Test D: Company 3 isolation
const com3Only = stmt.all({
    l_com_id: 3,
    l_loc_id: null,
    l_dept_id: null,
    l_month_start: '2026-11-01',
    l_month_end: '2026-11-30',
});
assert.equal(com3Only.length, 1);
assert.equal(com3Only[0].emp_code, 'API-000101');
assert.equal(com3Only[0].location_code, 'API');
assert.equal(com3Only[0].location_label, 'API - API Plant');
assert.equal(com3Only[0].present_days, 10);
assert.equal(com3Only[0].total_days, 10);

console.log(
    `PASS: Page 435 Monthly Attendance Summary SQL verified (${reportSql.length} chars, all 4 test suites passed).`
);
