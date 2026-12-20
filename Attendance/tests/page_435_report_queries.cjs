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
    reportSql.length <= 28500,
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
assert.ok(
    reportSql.includes('<div class="grp-hdr">') &&
        !reportSql.includes('class="grp-loc"') &&
        !reportSql.includes('class="grp-dept"'),
    'Location and Department header must render above the table header (.grp-hdr), not inside tbody'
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
    const dStr = s.slice(0, 10);
    if (fmt === 'MMDD') return dStr.slice(5, 7) + dStr.slice(8, 10);
    if (fmt === 'DAY') {
        const [y, m, d] = dStr.split('-').map(Number);
        return DAY_NAMES[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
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
        .replace(/\bWITH\s+month_dates\b/i, 'WITH RECURSIVE month_dates')
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/\bFROM\s+dual\b/gi, '')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(/\bcal_date\s*\+\s*1\b/g, "date(cal_date, '+1 day')")
        .replace(/\bl_calc_end\s*\+\s*1\b/g, "date(:l_calc_end, '+1 day')")
        .replace(/REGEXP_LIKE\s*\(([^,]+),\s*('[^']+')\)/gi, 'REGEXP_LIKE($1, $2) = 1')
        .replace(
            /(?<!:)\b(l_com_id|l_loc_id|l_dept_id|l_month_start|l_calc_end)\b/g,
            ':$1'
        );
}

function extractMainQuery(src) {
    const startMarker = 'WITH month_dates (cal_date) AS (';
    const i1 = src.indexOf(startMarker);
    assert.notEqual(i1, -1, 'Could not find start of main report SQL');
    const tail = src.slice(i1);
    const m = tail.match(/\r?\n[ \t]*\) LOOP\r?\n[ \t]*l_row_count/);
    assert.ok(m, 'Could not find end of main report SQL');
    return toSqlite(tail.slice(0, m.index));
}

const mainQuerySql = extractMainQuery(reportSql);

// 3. Create HRMS tables matching repository DDL + supplied TOUR_REQ & BRANCH_DEPO DDLs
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
    join_date TEXT,
    sep_date TEXT,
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

// 4. Seed master data, holidays & office schedules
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

-- Victory Day (Dec 16) as recurring Govt. Holiday
INSERT INTO t_holiday (holiday_date, is_recurring) VALUES ('2020-12-16', 1);

-- Office schedules:
--   HDO (com 1, loc 10): FRIDAY & SATURDAY weekends, ending 2026-11-30 (tests fallback into Dec!)
--   FAC (com 1, loc 11): FRIDAY & SATURDAY weekends, covering 2026 full year
INSERT INTO office_schedule VALUES (1, 10, '2026-01-01', '2026-11-30', 'FRIDAY', 'SATURDAY');
INSERT INTO office_schedule VALUES (1, 11, '2026-01-01', '2026-12-31', 'FRIDAY', 'SATURDAY');

-- Company 1, HDO, Market Survey
INSERT INTO employees VALUES (1001, 'IPI-001333', 'MD. SAIFUL', 'ISLAM', 100, 10, 2, 1, '2020-01-01', NULL, 1);
INSERT INTO employees VALUES (1002, 'IPI-006211', 'MD. HASANUR', 'RAHMAN', 100, 10, 3, 1, '2020-01-01', NULL, 1);
-- Employee 1004: ZERO rows in ATTENDANCE_DETAILS for Nov 2026, 2 days approved leave!
--   Expected Nov 2026: Total=30, Holiday=8, Leave=2, Absent=20, Present=0
INSERT INTO employees VALUES (1004, 'IPI-009999', 'NO ATT', 'RECORD', 100, 10, 3, 1, '2025-01-01', NULL, 1);
-- Employee 1005: Joined mid-December (2026-12-10) -> must NOT appear in Nov; in Dec (up to Dec 20) Total=11!
INSERT INTO employees VALUES (1005, 'IPI-010001', 'NEW', 'JOINER', 100, 10, 3, 1, '2026-12-10', NULL, 1);
-- Company 1, Factory, HRD
INSERT INTO employees VALUES (1003, 'IPI-002001', 'FACTORY', 'EMP', 101, 11, 1, 1, '2020-01-01', NULL, 1);
-- Company 3, API Plant, Production (must never appear for Company 1)
INSERT INTO employees VALUES (3001, 'API-000101', 'API', 'WORKER', 300, 30, 1, 3, '2020-01-01', NULL, 1);

INSERT INTO leave_types VALUES (1, 'CL', 'Casual Leave', 1);
INSERT INTO leave_types VALUES (2, 'SL', 'Sick Leave', 1);
INSERT INTO leave_types VALUES (3, 'EC', 'EL Encashment', 1);
`);

const insAtt = db.prepare(`
    INSERT INTO attendance_details (emp_id, attendance_date, status, late_in, early_out, remarks, com_id, weekend, holiday)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
`);

// Nov 2026 weekends (Fri/Sat): 6,7,13,14,20,21,27,28 -> 8 weekends, 22 working days
const NOV_WEEKENDS = new Set([6, 7, 13, 14, 20, 21, 27, 28]);
const novStr = (day) => `2026-11-${String(day).padStart(2, '0')}`;
// Dec 2026 (days 1..20): Fri/Sat = 4,5,11,12,18,19 (6) + Victory Day 16 (1) = 7 holidays, 13 working days
const DEC_WEEKENDS = new Set([4, 5, 11, 12, 18, 19]);
const decStr = (day) => `2026-12-${String(day).padStart(2, '0')}`;

// Employee 1001 Nov: Present=17, Late=1, Early=2, Absent=1, Leave=1, Tour=3, Holiday=8, Total=30
for (let day = 1; day <= 30; day++) {
    if (NOV_WEEKENDS.has(day)) {
        insAtt.run(1001, novStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
    } else if ([18, 19, 22, 23, 24].includes(day)) {
        insAtt.run(1001, novStr(day), 'A', '0', '0', 'Absent', 1, 0, 0);
    } else {
        const late = day === 2 ? '18' : '0';
        const early = day === 3 ? '0:25' : day === 4 ? '15' : '0';
        insAtt.run(1001, novStr(day), 'P', late, early, null, 1, 0, 0);
    }
}
// Duplicate shift row on Nov 1 for 1001
insAtt.run(1001, '2026-11-01', 'P', '0', '0', null, 1, 0, 0);

// Employee 1002 Nov: 0 Present, 22 Absent, 8 Holiday, 30 Total
for (let day = 1; day <= 30; day++) {
    if (NOV_WEEKENDS.has(day)) {
        insAtt.run(1002, novStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
    } else {
        insAtt.run(1002, novStr(day), 'A', '0', '0', 'Absent', 1, 0, 0);
    }
}

// Employee 1003 Nov (Factory): Holiday punch on Nov 6 -> Present=20, Leave=3, Holiday=7, Total=30
for (let day = 1; day <= 30; day++) {
    if (day === 6) {
        insAtt.run(1003, novStr(day), 'P', '20', '10', 'Weekly Holiday', 1, 1, 0);
    } else if (NOV_WEEKENDS.has(day)) {
        insAtt.run(1003, novStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
    } else if ([1, 2, 10].includes(day)) {
        insAtt.run(1003, novStr(day), 'A', '0', '0', 'Absent', 1, 0, 0);
    } else {
        insAtt.run(1003, novStr(day), 'P', '0', '0', null, 1, 0, 0);
    }
}

// December 2026 (up to Dec 20) — reproduce the user's exact 16 / 19 / 20 missing-rows scenario!
//   - 1001: has only 16 rows in ATTENDANCE_DETAILS (missing 4 days: Dec 4, 5 weekends, Dec 16 Victory Day, Dec 20)
//   - 1002: has 19 rows in ATTENDANCE_DETAILS (missing Dec 20 only)
//   - 1003: has all 20 rows in ATTENDANCE_DETAILS
//   - 1004: has 0 rows in ATTENDANCE_DETAILS
//   - 1005: joined Dec 10, has 5 rows in ATTENDANCE_DETAILS
for (let day = 1; day <= 20; day++) {
    if (![4, 5, 16, 20].includes(day)) {
        if (DEC_WEEKENDS.has(day)) {
            insAtt.run(1001, decStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
        } else {
            insAtt.run(1001, decStr(day), 'P', '0', '0', null, 1, 0, 0);
        }
    }
    if (day !== 20) {
        if (DEC_WEEKENDS.has(day)) {
            insAtt.run(1002, decStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
        } else if (day === 16) {
            insAtt.run(1002, decStr(day), 'G', '0', '0', 'Govt. Holiday', 1, 0, 1);
        } else {
            insAtt.run(1002, decStr(day), 'P', '0', '0', null, 1, 0, 0);
        }
    }
    if (DEC_WEEKENDS.has(day)) {
        insAtt.run(1003, decStr(day), 'W', '0', '0', 'Weekly Holiday', 1, 1, 0);
    } else if (day === 16) {
        insAtt.run(1003, decStr(day), 'G', '0', '0', 'Govt. Holiday', 1, 0, 1);
    } else {
        insAtt.run(1003, decStr(day), 'P', '0', '0', null, 1, 0, 0);
    }
}
// New joiner 1005 punched Dec 10, 13, 14, 15, 17 (5 days out of Dec 10..20 = 11 days: 4 holidays [11,12,16,18,19 = 5!], 6 working)
for (const day of [10, 13, 14, 15, 17]) {
    insAtt.run(1005, decStr(day), 'P', '0', '0', null, 1, 0, 0);
}

// Company 3 employee 3001: 10 rows in Nov 2026
for (let day = 1; day <= 10; day++) {
    insAtt.run(3001, novStr(day), 'P', '0', '0', null, 3, 0, 0);
}

// Leave, Tour, Short Leave & Short Tour seed data
db.exec(`
-- 1001 Nov: 1 approved leave (CL), 1 EC ignored, 3 working days tour (spans weekend 20,21), 1 pending tour ignored, 1 approved STour
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (1001, '1', '2026-11-18', '2026-11-18', 1, 'A');
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (1001, '3', '2026-11-24', '2026-11-24', 1, 'A');
INSERT INTO tour_req (empid, t_start_date, t_end_date, proposed_days, tour_purpose, tour_address, tour_status, com_id)
VALUES (1001, '2026-11-19', '2026-11-23', 5, 'Market Visit', 'Chattogram', 'a', 1);
INSERT INTO tour_req (empid, t_start_date, t_end_date, proposed_days, tour_purpose, tour_address, tour_status, com_id)
VALUES (1001, '2026-11-24', '2026-11-24', 1, 'Pending Visit', 'Sylhet', 'p', 1);
INSERT INTO short_leave_tour_req (empid, com_id, req_category, req_date, status)
VALUES (1001, 1, 'SHORT_TOUR', '2026-11-12', 'A');
INSERT INTO short_leave_tour_req (empid, com_id, req_category, req_date, status)
VALUES (1001, 1, 'SHORT_LEAVE', '2026-11-15', 'R');

-- 1004 Nov: ZERO attendance rows, 2 approved leave days (Nov 10 & 11) -> Holiday=8, Leave=2, Absent=20, Total=30!
INSERT INTO leave_request (empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status)
VALUES (1004, '1', '2026-11-10', '2026-11-11', 2, 'A');

-- 1003 Nov (Factory): cross-month leave Oct 30..Nov 2 + unlinked leave_consumption Nov 10 + 2 approved SLeaves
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

// Test A: November 2026 (completed month = 30 days), Company 1, All Locations
//   Must include 1001, 1002, 1003, AND 1004 (0 attendance rows!), EXCLUDE 1005 (joined Dec 10) and 3001 (Company 3)
const novCom1 = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: null,
    l_month_start: '2026-11-01',
    l_calc_end: '2026-11-30',
});
assert.equal(novCom1.length, 4, 'Nov 2026 Company 1 should include 4 employees (including 0-attendance 1004, excluding Dec joiner 1005 & Com 3)');
assert.deepEqual(
    novCom1.map((r) => `${r.location_code}|${r.department_name}|${r.emp_code}`),
    [
        'FAC|HRD|IPI-002001',
        'HDO|Market Survey|IPI-001333',
        'HDO|Market Survey|IPI-006211',
        'HDO|Market Survey|IPI-009999',
    ]
);

// Verify 1004 (ZERO attendance rows in Nov + 2 Leave days) -> exact user example!
const r1004 = novCom1[3];
assert.equal(r1004.present_days, 0);
assert.equal(r1004.holiday_days, 8);
assert.equal(r1004.leave_days, 2);
assert.equal(r1004.absent_days, 20);
assert.equal(r1004.tour_days, 0);
assert.equal(r1004.total_days, 30);

// Verify 1001 (matches screenshot row 6)
const r1001 = novCom1[1];
assert.equal(r1001.present_days, 17);
assert.equal(r1001.late_in_days, 1);
assert.equal(r1001.early_out_days, 2);
assert.equal(r1001.absent_days, 1);
assert.equal(r1001.leave_days, 1);
assert.equal(r1001.tour_days, 3);
assert.equal(r1001.holiday_days, 8);
assert.equal(r1001.total_days, 30);
assert.equal(r1001.stour_cnt, 1);

// Verify 1003 (Factory holiday punch + cross-month leave)
const r1003 = novCom1[0];
assert.equal(r1003.present_days, 20);
assert.equal(r1003.late_in_days, 0);
assert.equal(r1003.leave_days, 3);
assert.equal(r1003.holiday_days, 7);
assert.equal(r1003.total_days, 30);
assert.equal(r1003.sleave_cnt, 2);

// Test B: December 2026 as of Dec 20 (l_calc_end = 2026-12-20)
//   Previously 1001/1002/1003/1004 had 16/19/20/0 rows -> NOW ALL 4 full-month employees MUST show Total Days = 20!
//   And mid-month joiner 1005 (joined Dec 10) MUST show Total Days = 11 (Dec 10..20)!
const decCom1 = stmt.all({
    l_com_id: 1,
    l_loc_id: null,
    l_dept_id: null,
    l_month_start: '2026-12-01',
    l_calc_end: '2026-12-20',
});
assert.equal(decCom1.length, 5);
const byCode = Object.fromEntries(decCom1.map((r) => [r.emp_code, r]));

// 1001 had only 16 raw rows (missing Fri Dec 4, Sat Dec 5, Victory Day Dec 16, Sun Dec 20):
//   Dec 4,5 -> Holiday (from expired OFFICE_SCHEDULE fallback!), Dec 16 -> Holiday (from T_HOLIDAY!), Dec 20 -> Absent
//   Result: Present=12, Holiday=7, Absent=1, Total=20!
assert.equal(byCode['IPI-001333'].total_days, 20);
assert.equal(byCode['IPI-001333'].holiday_days, 7);
assert.equal(byCode['IPI-001333'].present_days, 12);
assert.equal(byCode['IPI-001333'].absent_days, 1);

// 1002 had 19 raw rows (missing Dec 20 only): Present=12, Holiday=7, Absent=1, Total=20!
assert.equal(byCode['IPI-006211'].total_days, 20);
assert.equal(byCode['IPI-006211'].holiday_days, 7);
assert.equal(byCode['IPI-006211'].present_days, 12);
assert.equal(byCode['IPI-006211'].absent_days, 1);

// 1003 had all 20 raw rows: Present=13, Holiday=7, Absent=0, Total=20!
assert.equal(byCode['IPI-002001'].total_days, 20);
assert.equal(byCode['IPI-002001'].holiday_days, 7);
assert.equal(byCode['IPI-002001'].present_days, 13);
assert.equal(byCode['IPI-002001'].absent_days, 0);

// 1004 had 0 raw rows in Dec: Present=0, Holiday=7, Absent=13, Total=20!
assert.equal(byCode['IPI-009999'].total_days, 20);
assert.equal(byCode['IPI-009999'].holiday_days, 7);
assert.equal(byCode['IPI-009999'].present_days, 0);
assert.equal(byCode['IPI-009999'].absent_days, 13);

// 1005 joined Dec 10: Dec 10..20 = 11 days (5 holidays: Dec 11,12,16,18,19; 5 present; 1 absent on Dec 20)
assert.equal(byCode['IPI-010001'].total_days, 11);
assert.equal(byCode['IPI-010001'].holiday_days, 5);
assert.equal(byCode['IPI-010001'].present_days, 5);
assert.equal(byCode['IPI-010001'].absent_days, 1);

// Universal invariant across all rows: Present + Absent + Leave + Tour + Holiday = Total Days
for (const r of [...novCom1, ...decCom1]) {
    assert.equal(
        r.present_days + r.absent_days + r.leave_days + r.tour_days + r.holiday_days,
        r.total_days,
        `Bucket sum mismatch for ${r.emp_code}`
    );
}

// Test C: Company 3 isolation in Nov 2026 -> 30 total days (10 Present, 20 Absent, 0 Holiday since no office_schedule for Com 3)
const com3Nov = stmt.all({
    l_com_id: 3,
    l_loc_id: null,
    l_dept_id: null,
    l_month_start: '2026-11-01',
    l_calc_end: '2026-11-30',
});
assert.equal(com3Nov.length, 1);
assert.equal(com3Nov[0].emp_code, 'API-000101');
assert.equal(com3Nov[0].present_days, 10);
assert.equal(com3Nov[0].absent_days, 20);
assert.equal(com3Nov[0].total_days, 30);

console.log(
    `PASS: Page 435 Monthly Attendance Summary SQL verified (${reportSql.length} chars, Nov 30-day & Dec 20-day calendar-complete tests all passed).`
);
