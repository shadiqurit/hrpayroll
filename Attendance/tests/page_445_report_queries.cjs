// Offline verification for Oracle APEX Page 445 - Daily Attendance Status Report
// Tests the ACTUAL SQL query extracted from dailyAttendance_page_445_report.sql
// using Node 24's built-in node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const repoRoot = path.resolve(root, '..');
const reportSql = fs.readFileSync(path.join(root, 'dailyAttendance_page_445_report.sql'), 'utf8');
const seedSql = fs.readFileSync(
    path.join(repoRoot, 'ReportDashboard', '03_seed_reports_and_permissions.sql'),
    'utf8'
);

// 1. Static guards: APEX limits, bind variables, Dashboard seed alignment, print & XSS safety
assert.ok(
    reportSql.length <= 28500,
    `Page 445 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
for (const bind of [
    ':G_COM_ID',
    ':P445_DATE',
    ':P445_LOCATION',
    ':P445_DEPARTMENT',
    ':PRINT_TIME'
]) {
    assert.ok(reportSql.includes(bind), `Must bind ${bind}`);
}
assert.ok(
    seedSql.includes("p_item_single_date => 'P445_DATE'") &&
        !seedSql.includes("p_item_single_date => 'P445_ATT_DATE'"),
    'Dashboard seed must map Page 445 single date to P445_DATE (matching :P445_DATE)'
);
assert.ok(
    reportSql.includes('http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png'),
    'Must preserve existing logo URL'
);
assert.ok(reportSql.includes('Daily Attendance Status'), 'Must preserve report subtitle');
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target inner class (.p445), never #divToPrint, so innerHTML printing keeps borders/styles'
);
assert.ok(
    reportSql.includes('@page') && reportSql.includes('portrait'),
    'Print stylesheet must specify A4 portrait'
);
assert.ok(reportSql.includes('HTF.ESCAPE_SC'), 'Must escape dynamic HTML values with HTF.ESCAPE_SC');
assert.ok(
    !reportSql.toLowerCase().includes('v_dept_attw'),
    'Rewritten report must query authoritative HRMS tables directly, not legacy v_dept_attw'
);

// 2. Setup SQLite with Oracle-compatible scalar functions
const db = new DatabaseSync(':memory:');
const DAY_NAMES = ['SUNDAY', 'MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY'];

db.function('TRUNC', { varargs: true }, (val) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    return String(val).slice(0, 10);
});
db.function('TO_NUMBER', (val) => (val == null ? null : Number(val)));
db.function('TO_CHAR', { varargs: true }, (val, fmt) => {
    if (val == null) return null;
    const s = String(val);
    if (!fmt) return s;
    const m = s.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2}))?/);
    if (!m) return s;
    const y = Number(m[1]);
    const mo = Number(m[2]);
    const d = Number(m[3]);
    const hh24 = Number(m[4] || 0);
    const mi = Number(m[5] || 0);
    if (fmt === 'MMDD') return `${String(mo).padStart(2, '0')}${String(d).padStart(2, '0')}`;
    if (fmt === 'DAY') return DAY_NAMES[new Date(Date.UTC(y, mo - 1, d)).getUTCDay()];
    if (fmt === 'HH12:MI AM') {
        const ampm = hh24 >= 12 ? 'PM' : 'AM';
        const hh12 = hh24 % 12 === 0 ? 12 : hh24 % 12;
        return `${String(hh12).padStart(2, '0')}:${String(mi).padStart(2, '0')} ${ampm}`;
    }
    return s;
});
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
        .replace(/\bFROM\s+dual\b/gi, '')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(/\bl_att_date\s*\+\s*1\b/g, "date(:l_att_date, '+1 day')")
        .replace(/REGEXP_LIKE\s*\(([^,]+),\s*('[^']+')\)/gi, 'REGEXP_LIKE($1, $2) = 1')
        .replace(/(?<!:)\b(l_com_id|l_loc_id|l_dept_id|l_att_date)\b/g, ':$1');
}

function extractMainQuery(src) {
    const startMarker = 'WITH scoped_emps AS (';
    const i1 = src.indexOf(startMarker);
    assert.notEqual(i1, -1, 'Could not find start of main report SQL');
    const tail = src.slice(i1);
    const m = tail.match(/\r?\n[ \t]*\) LOOP\r?\n[ \t]*-- Start a new Location/);
    assert.ok(m, 'Could not find end of main report SQL');
    return toSqlite(tail.slice(0, m.index));
}

const mainQuerySql = extractMainQuery(reportSql);

// 3. Create HRMS tables matching repository DDL
db.exec(`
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
    designation TEXT,
    grade INTEGER,
    sl INTEGER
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
    mc_id INTEGER,
    join_date TEXT,
    sep_date TEXT,
    status INTEGER DEFAULT 1
);
CREATE TABLE attendance_details (
    attendance_id INTEGER PRIMARY KEY AUTOINCREMENT,
    emp_id INTEGER,
    mc_id INTEGER,
    attendance_date TEXT,
    status TEXT,
    in_time TEXT,
    out_time TEXT,
    late_in TEXT,
    early_out TEXT,
    in_location TEXT,
    out_location TEXT,
    remarks TEXT,
    com_id INTEGER,
    weekend INTEGER DEFAULT 0,
    holiday INTEGER DEFAULT 0
);
CREATE TABLE att_devices (
    id INTEGER PRIMARY KEY,
    ip TEXT,
    detail TEXT
);
CREATE TABLE att_mcdata (
    userid INTEGER NOT NULL,
    atttime TEXT NOT NULL,
    device_id INTEGER NOT NULL
);
CREATE TABLE t_holiday (
    holiday_date TEXT,
    is_recurring INTEGER DEFAULT 0
);
CREATE TABLE office_schedule (
    com_id INTEGER,
    location_id INTEGER,
    schedule_start_date TEXT,
    schedule_end_date TEXT,
    weekend1 TEXT,
    weekend2 TEXT
);
CREATE TABLE leave_types (
    lt_id INTEGER PRIMARY KEY,
    short_code TEXT,
    leave_type_name TEXT
);
CREATE TABLE leave_request (
    leave_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER,
    leave_type TEXT,
    l_start_date TEXT,
    l_end_date TEXT,
    leave_status TEXT
);
CREATE TABLE leave_consumption (
    consumption_id INTEGER PRIMARY KEY AUTOINCREMENT,
    leave_id INTEGER,
    empid INTEGER,
    leave_type_id INTEGER,
    consumption_date TEXT,
    start_date TEXT,
    end_date TEXT
);
CREATE TABLE tour_req (
    tour_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    t_start_date TEXT NOT NULL,
    t_end_date TEXT NOT NULL,
    tour_status TEXT
);
`);

// 4. Seed realistic HRMS test data
db.exec(`
INSERT INTO branch_depo VALUES (10, 'HDO', 'Head Office');
INSERT INTO branch_depo VALUES (11, 'FAC', 'Factory');
INSERT INTO branch_depo VALUES (30, 'API', 'API Plant');

INSERT INTO departments VALUES (100, 'IT', 1);
INSERT INTO departments VALUES (101, 'HRD', 1);
INSERT INTO departments VALUES (300, 'Production', 3);

INSERT INTO designations VALUES (1, 'MANAGER', 5, 1);
INSERT INTO designations VALUES (2, 'SENIOR OFFICER', 8, 2);
INSERT INTO designations VALUES (3, 'OFFICER', 10, 3);

INSERT INTO att_devices VALUES (1, '10.0.0.1', 'HO Main Gate');
INSERT INTO att_devices VALUES (2, '10.0.0.2', 'HO Exit Gate');
INSERT INTO att_devices VALUES (3, '10.0.0.3', 'Factory Gate 1');

-- Recurring Victory Day (Dec 16)
INSERT INTO t_holiday VALUES ('2020-12-16', 1);

-- Office Schedule: FRIDAY & SATURDAY weekend for HDO & Factory
INSERT INTO office_schedule VALUES (1, 10, '2026-01-01', '2026-12-31', 'FRIDAY', 'SATURDAY');
INSERT INTO office_schedule VALUES (1, 11, '2026-01-01', '2026-12-31', 'FRIDAY', 'SATURDAY');

INSERT INTO leave_types VALUES (1, 'CL', 'Casual Leave');
INSERT INTO leave_types VALUES (2, 'SL', 'Sick Leave');
INSERT INTO leave_types VALUES (3, 'EC', 'EL Encashment');

-- Company 1, HDO, IT
INSERT INTO employees VALUES (1001, 'IPI-0001', 'ALICE', 'RAHMAN',   100, 10, 1, 1, 5001, '2019-01-01', NULL, 1);
INSERT INTO employees VALUES (1002, 'IPI-0002', 'BOB',   'KARIM',    100, 10, 2, 1, 5002, '2021-05-01', NULL, 1);
INSERT INTO employees VALUES (1003, 'IPI-0003', 'CAROL', 'HASAN',    100, 10, 3, 1, 5003, '2022-06-01', NULL, 1);
INSERT INTO employees VALUES (1004, 'IPI-0004', 'DAVE',  'HOSSAIN',  100, 10, 3, 1, 5004, '2023-01-01', NULL, 1);
INSERT INTO employees VALUES (1005, 'IPI-0005', 'EVE',   'SULTANA',  100, 10, 3, 1, 5005, '2024-01-01', NULL, 1);
-- Inactive employee (status = 0 -> must be excluded)
INSERT INTO employees VALUES (1006, 'IPI-0006', 'OLD',   'EMP',      100, 10, 3, 1, 5006, '2018-01-01', '2025-01-01', 0);
-- Future joiner (joined Dec 25 -> must be excluded on Dec 21)
INSERT INTO employees VALUES (1007, 'IPI-0007', 'NEW',   'JOINER',   100, 10, 3, 1, 5007, '2026-12-25', NULL, 1);

-- Company 1, Factory, HRD
INSERT INTO employees VALUES (1010, 'IPI-0010', 'FRANK', 'ISLAM',    101, 11, 2, 1, 5010, '2020-02-01', NULL, 1);

-- Company 3, API Plant, Production (must never leak into Company 1)
INSERT INTO employees VALUES (3001, 'API-0001', 'ZARA',  'KHAN',     300, 30, 1, 3, 9001, '2020-01-01', NULL, 1);

-- Working day: Monday 2026-12-21
-- 1001: Present, Late='18', Early='0:25', in_location='1' (device ID -> HO Main Gate), out_location='Manual Exit' (text)
INSERT INTO attendance_details (emp_id, mc_id, attendance_date, status, in_time, out_time, late_in, early_out, in_location, out_location, remarks, com_id, weekend, holiday)
VALUES (1001, 5001, '2026-12-21', 'P', '2026-12-21 09:18:00', '2026-12-21 16:35:00', '18', '0:25', '1', 'Manual Exit', NULL, 1, 0, 0);
-- Duplicate Absent row for 1001 on same date (must deduplicate to Present row)
INSERT INTO attendance_details (emp_id, mc_id, attendance_date, status, in_time, out_time, late_in, early_out, in_location, out_location, remarks, com_id, weekend, holiday)
VALUES (1001, 5001, '2026-12-21', 'A', NULL, NULL, '0', '0', NULL, NULL, 'Absent', 1, 0, 0);

-- 1002: Present, on-time, in_location/out_location NULL -> resolved from ATT_MCDATA + ATT_DEVICES!
INSERT INTO attendance_details (emp_id, mc_id, attendance_date, status, in_time, out_time, late_in, early_out, in_location, out_location, remarks, com_id, weekend, holiday)
VALUES (1002, 5002, '2026-12-21', 'P', '2026-12-21 08:55:00', '2026-12-21 17:05:00', '0', '0', NULL, NULL, NULL, 1, 0, 0);
INSERT INTO att_mcdata VALUES (5002, '2026-12-21 08:55:00', 1);
INSERT INTO att_mcdata VALUES (5002, '2026-12-21 17:05:00', 2);

-- 1003: Stored as 'A' in ATTENDANCE_DETAILS, but has Approved CL Leave -> must classify as 'L'!
INSERT INTO attendance_details (emp_id, mc_id, attendance_date, status, in_time, out_time, late_in, early_out, in_location, out_location, remarks, com_id, weekend, holiday)
VALUES (1003, 5003, '2026-12-21', 'A', NULL, NULL, '0', '0', NULL, NULL, 'Absent', 1, 0, 0);
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, leave_status)
VALUES (1003, '1', '2026-12-21', '2026-12-22', 'A');

-- 1004: NO row in ATTENDANCE_DETAILS, but has Approved Tour -> must classify as 'T'!
INSERT INTO tour_req (empid, t_start_date, t_end_date, tour_status)
VALUES (1004, '2026-12-20', '2026-12-22', 'A');

-- 1005: NO row in ATTENDANCE_DETAILS, only has Approved EC (Encashment) -> must classify as 'A' (not 'L')!
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, leave_status)
VALUES (1005, '3', '2026-12-21', '2026-12-21', 'A');

-- 1010 (Factory/HRD): Present on working day Dec 21
INSERT INTO attendance_details (emp_id, mc_id, attendance_date, status, in_time, out_time, late_in, early_out, in_location, out_location, remarks, com_id, weekend, holiday)
VALUES (1010, 5010, '2026-12-21', 'P', '2026-12-21 08:00:00', '2026-12-21 17:00:00', '0', '0', '3', '3', NULL, 1, 0, 0);

-- Holiday work test on Friday 2026-12-18 (Weekend): 1010 punched -> Present with late_mins = 0!
INSERT INTO attendance_details (emp_id, mc_id, attendance_date, status, in_time, out_time, late_in, early_out, in_location, out_location, remarks, com_id, weekend, holiday)
VALUES (1010, 5010, '2026-12-18', 'P', '2026-12-18 09:20:00', '2026-12-18 15:00:00', '20', '120', '3', '3', 'Weekly Holiday', 1, 1, 0);

-- Company 3 row on Dec 21
INSERT INTO attendance_details (emp_id, mc_id, attendance_date, status, in_time, out_time, late_in, early_out, in_location, out_location, remarks, com_id, weekend, holiday)
VALUES (3001, 9001, '2026-12-21', 'P', '2026-12-21 09:00:00', '2026-12-21 17:00:00', '0', '0', NULL, NULL, NULL, 3, 0, 0);
`);

const stmt = db.prepare(mainQuerySql);

// Test A: Dashboard default launch — Date only (Location=NULL, Department=NULL) for Company 1
const dec21All = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: null,
    l_att_date: '2026-12-21'
});
assert.equal(dec21All.length, 6, 'Should return 6 active Company 1 employees (5 HDO/IT + 1 FAC/HRD; excluding inactive, future joiner & Com 3)');

// Verify grouping & seniority ordering (FAC - Factory / HRD comes alphabetically before HDO - Head Office / IT)
assert.deepEqual(
    dec21All.map((r) => `${r.location_label}|${r.department_name}|${r.emp_code}`),
    [
        'FAC - Factory|HRD|IPI-0010',
        'HDO - Head Office|IT|IPI-0001',
        'HDO - Head Office|IT|IPI-0002',
        'HDO - Head Office|IT|IPI-0003',
        'HDO - Head Office|IT|IPI-0004',
        'HDO - Head Office|IT|IPI-0005'
    ]
);

const byCode = Object.fromEntries(dec21All.map((r) => [r.emp_code, r]));

// 1001: Present, deduplicated, numeric late + HH:MI early, device ID + literal out_location
assert.equal(byCode['IPI-0001'].final_status, 'P');
assert.equal(byCode['IPI-0001'].punch_in, '09:18 AM');
assert.equal(byCode['IPI-0001'].punch_out, '04:35 PM');
assert.equal(byCode['IPI-0001'].late_mins, 18);
assert.equal(byCode['IPI-0001'].late_disp, '18');
assert.equal(byCode['IPI-0001'].early_mins, 25);
assert.equal(byCode['IPI-0001'].early_disp, '0:25');
assert.equal(byCode['IPI-0001'].in_loc_disp, 'HO Main Gate');
assert.equal(byCode['IPI-0001'].out_loc_disp, 'Manual Exit');

// 1002: Present, on-time, punch locations resolved from ATT_MCDATA + ATT_DEVICES
assert.equal(byCode['IPI-0002'].final_status, 'P');
assert.equal(byCode['IPI-0002'].late_mins, 0);
assert.equal(byCode['IPI-0002'].late_disp, null);
assert.equal(byCode['IPI-0002'].early_mins, 0);
assert.equal(byCode['IPI-0002'].in_loc_disp, 'HO Main Gate');
assert.equal(byCode['IPI-0002'].out_loc_disp, 'HO Exit Gate');

// 1003: Approved CL overrides 'A' -> 'L'
assert.equal(byCode['IPI-0003'].final_status, 'L');

// 1004: Approved Tour without attendance row -> 'T'
assert.equal(byCode['IPI-0004'].final_status, 'T');

// 1005: Approved EC (Encashment) ignored -> 'A'
assert.equal(byCode['IPI-0005'].final_status, 'A');

// 1010: Factory device resolved
assert.equal(byCode['IPI-0010'].final_status, 'P');
assert.equal(byCode['IPI-0010'].in_loc_disp, 'Factory Gate 1');
assert.equal(byCode['IPI-0010'].out_loc_disp, 'Factory Gate 1');

// Test B: Location-only filter (HDO = 10)
const hdoOnly = stmt.all({
    l_com_id: 1,
    l_loc_id: 10,
    l_dept_id: null,
    l_att_date: '2026-12-21'
});
assert.equal(hdoOnly.length, 5);
assert.ok(hdoOnly.every((r) => r.location_label === 'HDO - Head Office'));

// Test C: Department-only filter (HRD = 101)
const hrdOnly = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: 101,
    l_att_date: '2026-12-21'
});
assert.equal(hrdOnly.length, 1);
assert.equal(hrdOnly[0].emp_code, 'IPI-0010');

// Test D: Friday Weekend (2026-12-18) — missing rows classify as 'W'; punched employee 1010 is 'P' with 0 late/early
const friRows = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: null,
    l_att_date: '2026-12-18'
});
const friByCode = Object.fromEntries(friRows.map((r) => [r.emp_code, r]));
assert.equal(friByCode['IPI-0001'].final_status, 'W', 'Missing row on Friday must classify as W via OFFICE_SCHEDULE');
assert.equal(friByCode['IPI-0010'].final_status, 'P', 'Punched employee on Friday must classify as P');
assert.equal(friByCode['IPI-0010'].late_mins, 0, 'Holiday punch must not count as Late IN');
assert.equal(friByCode['IPI-0010'].early_mins, 0, 'Holiday punch must not count as Early Out');

// Test E: Recurring Govt. Holiday (Victory Day 2026-12-16) — missing rows classify as 'G'
const holRows = stmt.all({
    l_com_id: 1,
    l_loc_id: 10,
    l_dept_id: 100,
    l_att_date: '2026-12-16'
});
assert.equal(holRows.length, 5);
assert.ok(holRows.every((r) => r.final_status === 'G'), 'Missing rows on Dec 16 must classify as G via T_HOLIDAY');

// Test F: Company 3 isolation
const com3Rows = stmt.all({
    l_com_id: 3,
    l_loc_id: null,
    l_dept_id: null,
    l_att_date: '2026-12-21'
});
assert.equal(com3Rows.length, 1);
assert.equal(com3Rows[0].emp_code, 'API-0001');

console.log(
    `PASS: Page 445 Daily Attendance Status SQL verified (${reportSql.length} chars; dashboard seed, optional filters, P/A/L/T/W/G classification, late/early parsing, device locations & company isolation all passed).`
);
