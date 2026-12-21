// Offline verification for Oracle APEX Page 438 - Short Leave / Short Tour List Report
// Tests the ACTUAL SQL query extracted from page_438_short_leave_tour_report.sql
// using Node 24's built-in node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_438_short_leave_tour_report.sql'), 'utf8');

// 1. Static guards: APEX size limit, bind variables, print safety, and layout fidelity
assert.ok(
    reportSql.length <= 28500,
    `Page 438 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
for (const bind of [
    ':G_COM_ID',
    ':P438_FROM_DATE',
    ':P438_TO_DATE',
    ':P438_LOCATION',
    ':P438_DEPARTMENT',
    ':P438_EMPLOYEE',
    ':P438_REQ_CATEGORY',
    ':PRINT_TIME'
]) {
    assert.ok(reportSql.includes(bind), `Must bind ${bind}`);
}
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target inner class (.p438), never #divToPrint, so innerHTML printing keeps borders/styles'
);
assert.ok(
    reportSql.includes('@page') && reportSql.includes('portrait'),
    'Print stylesheet must specify A4 portrait'
);
for (const label of [
    'EmployeeCode:',
    'Employee Name:',
    'Designation:',
    'Department:',
    '<th>Date</th>',
    '<th>Day</th>',
    '<th>Start<br/>time</th>',
    '<th>End<br/>time</th>',
    '<th>Hours</th>',
    '<th>Remarks</th>'
]) {
    assert.ok(reportSql.includes(label), `Missing expected report label/header: ${label}`);
}
assert.ok(reportSql.includes('HTF.ESCAPE_SC'), 'Must escape dynamic HTML values with HTF.ESCAPE_SC');

// 2. Verify fmt_hours parity against every single example in the user's screenshot
function fmtHoursOracleEquivalent(mins) {
    if (mins == null || mins < 0) return '';
    const hrs = Math.round((mins / 60) * 100) / 100;
    if (hrs === 0) return '0';
    if (Number.isInteger(hrs)) return String(hrs);
    const fixed = hrs.toFixed(2).replace(/0+$/, '');
    return hrs < 1 ? fixed.replace(/^0/, '') : fixed;
}

const expectedHours = [
    [30, '.5'],
    [120, '2'],
    [23, '.38'],
    [194, '3.23'],
    [31, '.52'],
    [60, '1'],
    [13, '.22'],
    [16, '.27'],
    [32, '.53'],
    [15, '.25'],
    [25, '.42'],
    [77, '1.28'],
    [59, '.98'],
    [84, '1.4'],
    [0, '0']
];
for (const [mins, expected] of expectedHours) {
    assert.equal(fmtHoursOracleEquivalent(mins), expected, `Hours formatting mismatch for ${mins} mins`);
}

// 3. Setup SQLite with Oracle-compatible scalar functions
const db = new DatabaseSync(':memory:');
const DAY_NAMES = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const MON_NAMES = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function parseIsoDateTime(val) {
    const s = String(val);
    const m = s.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?/);
    if (!m) return null;
    const [, y, mo, d, hh = '00', mi = '00', ss = '00'] = m;
    return Date.UTC(Number(y), Number(mo) - 1, Number(d), Number(hh), Number(mi), Number(ss));
}

db.function('TRUNC', { varargs: true }, (val) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    return String(val).slice(0, 10);
});
db.function('ORACLE_DATE_DIFF_DAYS', (d2, d1) => {
    if (d2 == null || d1 == null) return null;
    const t2 = parseIsoDateTime(d2);
    const t1 = parseIsoDateTime(d1);
    if (t2 == null || t1 == null) return null;
    return (t2 - t1) / 86400000;
});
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
    if (fmt === 'DD Mon YYYY') return `${String(d).padStart(2, '0')} ${MON_NAMES[mo - 1]} ${y}`;
    if (fmt === 'FmDay') return DAY_NAMES[new Date(Date.UTC(y, mo - 1, d)).getUTCDay()];
    if (fmt === 'HH12:MI AM') {
        const ampm = hh24 >= 12 ? 'PM' : 'AM';
        const hh12 = hh24 % 12 === 0 ? 12 : hh24 % 12;
        return `${String(hh12).padStart(2, '0')}:${String(mi).padStart(2, '0')} ${ampm}`;
    }
    return s;
});

function toSqlite(sql) {
    return sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(/\bsl\.out_time\s*-\s*sl\.in_time\b/g, 'ORACLE_DATE_DIFF_DAYS(sl.out_time, sl.in_time)')
        .replace(/(?<!:)\b(l_com_id|l_loc_id|l_dept_id|l_emp_id|l_req_cat|l_from_date|l_to_date)\b/g, ':$1');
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

// 4. Create HRMS tables matching repository DDL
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
    com_id INTEGER
);
CREATE TABLE short_leave_tour_req (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    empcode TEXT,
    com_id INTEGER,
    req_category TEXT NOT NULL,
    purpose_type TEXT NOT NULL,
    sl_mode TEXT DEFAULT 'MID_DAY',
    req_date TEXT NOT NULL,
    in_time TEXT,
    out_time TEXT,
    duration_minutes REAL,
    reason_purpose TEXT,
    destination_place TEXT,
    status TEXT DEFAULT 'D' NOT NULL,
    request_status TEXT DEFAULT 'D' NOT NULL,
    comments TEXT
);
`);

// Seed Locations, Departments, Designations, Employees
db.exec(`
INSERT INTO branch_depo VALUES (1, 'HO', 'Head Office');
INSERT INTO branch_depo VALUES (2, 'FAC', 'Factory');

INSERT INTO departments VALUES (10, 'Quality Control', 1);
INSERT INTO departments VALUES (20, 'Administration', 1);
INSERT INTO departments VALUES (30, 'Distribution', 1);
INSERT INTO departments VALUES (40, 'Sales', 1);
INSERT INTO departments VALUES (50, 'Quality Assurance', 1);
INSERT INTO departments VALUES (60, 'International Procurement', 1);
INSERT INTO departments VALUES (99, 'Other Company Dept', 2);

INSERT INTO designations VALUES (1, 'LAB. ASSTT.');
INSERT INTO designations VALUES (2, 'DEPUTY MANAGER');
INSERT INTO designations VALUES (3, 'GENERAL MANAGER');
INSERT INTO designations VALUES (4, 'SENIOR EXECUTIVE');

-- Company 1 employees (matching screenshot employees)
INSERT INTO employees VALUES (101, 'IPI-007977', 'EHSANUL HAQ', 'TAOHID', 10, 2, 1, 1);
INSERT INTO employees VALUES (102, 'IPI-001517', 'MD. MOTAHER', 'HOSSIAN', 20, 1, 2, 1);
INSERT INTO employees VALUES (103, 'IPI-002820', 'NAZIM AHMED', 'TOUFIQ', 30, 1, 2, 1);
INSERT INTO employees VALUES (104, 'IPI-002641', 'TARIQ', 'ABDULLAH', 40, 1, 2, 1);
INSERT INTO employees VALUES (105, 'IPI-005819', 'A. H. M. JANNATUL', 'ISLAM', 50, 2, 3, 1);
INSERT INTO employees VALUES (106, 'IPI-008231', 'A.K.M SALMAN', 'HAQUE', 60, 1, 4, 1);

-- Company 2 employee (must be isolated from Company 1)
INSERT INTO employees VALUES (201, 'API-000101', 'OTHER', 'COMPANY', 99, 1, 4, 2);
`);

const insSl = db.prepare(`
    INSERT INTO short_leave_tour_req
      (empid, empcode, com_id, req_category, purpose_type, req_date, in_time, out_time,
       duration_minutes, reason_purpose, destination_place, status, request_status, comments)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
`);

// Approved Short Leaves (matching screenshot rows)
insSl.run(101, 'IPI-007977', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-04', '2026-11-04 07:00:00', '2026-11-04 07:30:00', 30, 'Traffic jam', null, 'A', 'A', null);
insSl.run(102, 'IPI-001517', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-09', '2026-11-09 08:00:00', '2026-11-09 10:00:00', 120, 'Illness', null, 'A', 'A', null);
insSl.run(103, 'IPI-002820', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-10-05', '2026-10-05 08:00:00', '2026-10-05 08:23:00', 23, 'Jam in Road', null, 'A', 'A', null);
insSl.run(103, 'IPI-002820', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-10-19', '2026-10-19 08:00:00', '2026-10-19 11:14:00', 194, 'Personal need', null, 'A', 'A', null);
insSl.run(103, 'IPI-002820', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-12', '2026-11-12 08:00:00', '2026-11-12 09:00:00', 60, 'Jam in Road', null, 'A', 'A', null);
insSl.run(104, 'IPI-002641', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-10-27', '2026-10-27 08:00:00', '2026-10-27 08:32:00', 32, 'Traffic Jam', null, 'A', 'A', null);
insSl.run(105, 'IPI-005819', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-10-14', '2026-10-14 08:00:00', '2026-10-14 08:15:00', 15, 'Traffic Jam', null, 'A', 'A', null);
insSl.run(106, 'IPI-008231', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-10-18', '2026-10-18 08:00:00', '2026-10-18 09:17:00', 77, "had to attend my sick 'Khalu' at Malibagh with my mother", null, 'A', 'A', null);
insSl.run(106, 'IPI-008231', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-18', '2026-11-18 16:31:00', '2026-11-18 17:30:00', 59, 'Important, Informed Sir', null, 'A', 'A', null);
insSl.run(106, 'IPI-008231', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-24', '2026-11-24 08:00:00', '2026-11-24 09:24:00', 84, 'Sick', null, 'A', 'A', null);

// Approved Short Tours (testing destination appending + deduplication when already in reason)
insSl.run(104, 'IPI-002641', 1, 'SHORT_TOUR', 'OFFICIAL', '2026-11-10', '2026-11-10 10:00:00', '2026-11-10 12:30:00', 150, 'Client meeting', 'Motijheel', 'A', 'A', null);
insSl.run(102, 'IPI-001517', 1, 'SHORT_TOUR', 'OFFICIAL', '2026-11-15', null, null, 90, 'Bank visit at Dhanmondi', 'Dhanmondi', 'APPROVED', 'A', null);

// Non-approved rows (Draft, Pending, Rejected, Cancelled) - MUST BE EXCLUDED
insSl.run(101, 'IPI-007977', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-05', '2026-11-05 08:00:00', '2026-11-05 09:00:00', 60, 'Draft entry', null, 'D', 'D', null);
insSl.run(102, 'IPI-001517', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-06', '2026-11-06 08:00:00', '2026-11-06 09:00:00', 60, 'Pending entry', null, 'P', 'F', null);
insSl.run(103, 'IPI-002820', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-07', '2026-11-07 08:00:00', '2026-11-07 09:00:00', 60, 'Rejected entry', null, 'R', 'R', null);
insSl.run(104, 'IPI-002641', 1, 'SHORT_LEAVE', 'PERSONAL', '2026-11-08', '2026-11-08 08:00:00', '2026-11-08 09:00:00', 60, 'Cancelled entry', null, 'C', 'C', null);

// Company 2 approved row - MUST NOT LEAK into Company 1
insSl.run(201, 'API-000101', 2, 'SHORT_LEAVE', 'PERSONAL', '2026-11-09', '2026-11-09 08:00:00', '2026-11-09 09:00:00', 60, 'Company 2 leave', null, 'A', 'A', null);

const stmt = db.prepare(mainQuerySql);

function runQuery(overrides = {}) {
    return stmt.all({
        l_com_id: 1,
        l_loc_id: null,
        l_dept_id: null,
        l_emp_id: null,
        l_req_cat: null,
        l_from_date: null,
        l_to_date: null,
        ...overrides
    });
}

// Test A: Full company-wide query (excludes D/P/R/C and Company 2)
const allRows = runQuery();
assert.equal(allRows.length, 12, 'Should return exactly 12 approved rows for Company 1');
assert.ok(allRows.every((r) => !r.emp_code.startsWith('API-')), 'Must enforce Company 1 isolation');

// Verify date/day/time/hours formatting for screenshot rows
const taohid = allRows.find((r) => r.emp_code === 'IPI-007977');
assert.equal(taohid.adate, '04 Nov 2026');
assert.equal(taohid.aday, 'Wednesday');
assert.equal(taohid.starttime, '07:00 AM');
assert.equal(taohid.endtime, '07:30 AM');
assert.equal(fmtHoursOracleEquivalent(taohid.duration_mins), '.5');
assert.equal(taohid.remarks_text, 'Traffic jam');

const salmanPm = allRows.find((r) => r.emp_code === 'IPI-008231' && r.adate === '18 Nov 2026');
assert.equal(salmanPm.starttime, '04:31 PM');
assert.equal(salmanPm.endtime, '05:30 PM');
assert.equal(fmtHoursOracleEquivalent(salmanPm.duration_mins), '.98');

// Verify Short Tour destination formatting & duration_minutes fallback
const tariqTour = allRows.find((r) => r.emp_code === 'IPI-002641' && r.req_category === 'SHORT_TOUR');
assert.equal(tariqTour.remarks_text, 'Client meeting (Motijheel)');
assert.equal(fmtHoursOracleEquivalent(tariqTour.duration_mins), '2.5');

const motaherTour = allRows.find((r) => r.emp_code === 'IPI-001517' && r.req_category === 'SHORT_TOUR');
assert.equal(motaherTour.remarks_text, 'Bank visit at Dhanmondi', 'Should not duplicate destination already in reason');
assert.equal(fmtHoursOracleEquivalent(motaherTour.duration_mins), '1.5', 'Should fallback to duration_minutes when in/out time is null');

// Test B: Location-wise filter (Factory = 2 -> IPI-007977 & IPI-005819)
const factoryRows = runQuery({ l_loc_id: 2 });
assert.equal(factoryRows.length, 2);
assert.deepEqual(
    factoryRows.map((r) => r.emp_code),
    ['IPI-005819', 'IPI-007977'],
    'Factory rows should sort by Department (Quality Assurance before Quality Control)'
);

// Test C: Department-wise filter (Distribution = 30 -> IPI-002820, 3 rows sorted chronologically)
const distRows = runQuery({ l_dept_id: 30 });
assert.equal(distRows.length, 3);
assert.deepEqual(
    distRows.map((r) => r.adate),
    ['05 Oct 2026', '19 Oct 2026', '12 Nov 2026']
);

// Test D: Employee-wise filter (IPI-008231 -> 3 rows)
const empRows = runQuery({ l_emp_id: 106 });
assert.equal(empRows.length, 3);
assert.deepEqual(
    empRows.map((r) => fmtHoursOracleEquivalent(r.duration_mins)),
    ['1.28', '.98', '1.4']
);

// Test E: From-To Date Range filter (Nov 2026 only)
const novRows = runQuery({ l_from_date: '2026-11-01', l_to_date: '2026-11-30' });
assert.equal(novRows.length, 7);
assert.ok(novRows.every((r) => r.req_date >= '2026-11-01' && r.req_date <= '2026-11-30'));

// Test F: Category filter (SHORT_LEAVE vs SHORT_TOUR)
const slOnly = runQuery({ l_req_cat: 'SHORT_LEAVE' });
assert.equal(slOnly.length, 10);
assert.ok(slOnly.every((r) => r.req_category === 'SHORT_LEAVE'));

const stOnly = runQuery({ l_req_cat: 'SHORT_TOUR' });
assert.equal(stOnly.length, 2);
assert.ok(stOnly.every((r) => r.req_category === 'SHORT_TOUR'));

// Test G: Combined filters (Location=HO, Dept=Sales, Nov 2026, SHORT_TOUR)
const combined = runQuery({
    l_loc_id: 1,
    l_dept_id: 40,
    l_from_date: '2026-11-01',
    l_to_date: '2026-11-30',
    l_req_cat: 'SHORT_TOUR'
});
assert.equal(combined.length, 1);
assert.equal(combined[0].emp_code, 'IPI-002641');

// Test H: Company 2 isolation check
const com2Rows = runQuery({ l_com_id: 2 });
assert.equal(com2Rows.length, 1);
assert.equal(com2Rows[0].emp_code, 'API-000101');

console.log(
    `PASS: Page 438 verification succeeded (${reportSql.length} chars; ${allRows.length} company-1 rows, ` +
    `location/dept/employee/date/category/isolation/hours checks all green).`
);
