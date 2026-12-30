// Offline verification for Oracle APEX Page 437 - Employee Wise Late Attendance Details Report
// Tests the ACTUAL SQL query extracted from page_437_late_attendance_details.sql
// using Node 24's built-in node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const repoRoot = path.resolve(root, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_437_late_attendance_details.sql'), 'utf8');
const seedSql = fs.readFileSync(
    path.join(repoRoot, 'ReportDashboard', '03_seed_reports_and_permissions.sql'),
    'utf8'
);

// 1. Static guards: APEX size limit, Page 437 bind items, Dashboard seed, print & XSS safety
assert.ok(
    reportSql.length <= 28500,
    `Page 437 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
for (const bind of [
    ':P437_EMPLOYEE',
    ':P437_FROM_DATE',
    ':P437_TO_DATE',
    ':G_COM_ID',
    ':PRINT_TIME'
]) {
    assert.ok(reportSql.includes(bind), `Must bind ${bind}`);
}
assert.ok(
    seedSql.includes("p_code            => 'ATT_LATE_DETAILS'") &&
        seedSql.includes('p_page_no         => 437') &&
        seedSql.includes("p_item_employee   => 'P437_EMPLOYEE'") &&
        seedSql.includes("p_item_from_date  => 'P437_FROM_DATE'") &&
        seedSql.includes("p_item_to_date    => 'P437_TO_DATE'"),
    'Dashboard seed must register Page 437 with matching P437_* items'
);
assert.ok(
    reportSql.includes('http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png'),
    'Must preserve company logo URL'
);
assert.ok(reportSql.includes('Late Attendance Details'), 'Must include report subtitle');
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target inner class (.p437), never #divToPrint, so innerHTML printing keeps borders/styles'
);
assert.ok(
    reportSql.includes('@page') && reportSql.includes('portrait'),
    'Print stylesheet must specify A4 portrait'
);
assert.ok(reportSql.includes('HTF.ESCAPE_SC'), 'Must escape dynamic HTML values with HTF.ESCAPE_SC');
for (const lbl of [
    'EmployeeCode:',
    'Employee Name:',
    'Designation:',
    'Department:',
    'Attendance Summary:',
    'Total Present:',
    'Total Leave:',
    'Total Absent:',
    'Total Tour:',
    'Total Late IN:',
    'Total Early Out:'
]) {
    assert.ok(reportSql.includes(lbl), `Must include label "${lbl}"`);
}

// 2. Setup SQLite with Oracle-compatible scalar functions
const db = new DatabaseSync(':memory:');
const DAY_NAMES_UPPER = ['SUNDAY', 'MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY'];
const DAY_NAMES_TITLE = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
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
db.function('TO_NUMBER', (val) => (val == null ? null : Number(val)));
db.function('LPAD', (val, len, pad) => (val == null ? null : String(val).padStart(Number(len), String(pad))));
db.function('MOD', (a, b) => (a == null || b == null ? null : Number(a) % Number(b)));
db.function('GREATEST', (a, b) => (a == null || b == null ? null : Math.max(Number(a), Number(b))));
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
    if (fmt === 'MMDD') return `${String(mo).padStart(2, '0')}${String(d).padStart(2, '0')}`;
    if (fmt === 'DAY') return DAY_NAMES_UPPER[new Date(Date.UTC(y, mo - 1, d)).getUTCDay()];
    if (fmt === 'FmDay') return DAY_NAMES_TITLE[new Date(Date.UTC(y, mo - 1, d)).getUTCDay()];
    if (fmt === 'DD Mon YYYY') return `${String(d).padStart(2, '0')} ${MON_NAMES[mo - 1]} ${y}`;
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
        .replace(/^WITH\s+period_dates/i, 'WITH RECURSIVE period_dates')
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/\bFROM\s+dual\b/gi, '')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(/\bcal_date\s*\+\s*1\b/g, "date(cal_date, '+1 day')")
        .replace(/\bl_eff_to\s*\+\s*1\b/g, "date(:l_eff_to, '+1 day')")
        .replace(
            /\(CAST\(([^)]+)\s+AS\s+DATE\)\s*-\s*CAST\(([^)]+)\s+AS\s+DATE\)\)/gi,
            'ORACLE_DATE_DIFF_DAYS($1, $2)'
        )
        .replace(/REGEXP_LIKE\s*\(([^,]+),\s*('[^']+')\)/gi, 'REGEXP_LIKE($1, $2) = 1')
        .replace(
            /(?<!:)\b(l_eff_from|l_eff_to|l_emp_id|l_com_id|l_emp_com_id|l_emp_branch_id|l_emp_join_date|l_emp_sep_date)\b/g,
            ':$1'
        );
}

function extractMainQuery(src) {
    const startMarker = 'WITH period_dates (cal_date) AS (';
    const i1 = src.indexOf(startMarker);
    assert.notEqual(i1, -1, 'Could not find start of main report SQL');
    const tail = src.slice(i1);
    const m = tail.match(/\r?\n[ \t]*\) LOOP\r?\n[ \t]*-- Accumulate period-wide/);
    assert.ok(m, 'Could not find end of main report SQL');
    return toSqlite(tail.slice(0, m.index));
}

const mainQuerySql = extractMainQuery(reportSql);

// 3. Create HRMS tables matching repository DDL
db.exec(`
CREATE TABLE attendance_details (
    attendance_id NUMBER PRIMARY KEY,
    emp_id NUMBER,
    attendance_date TEXT,
    regular_in_time TEXT,
    regular_out_time TEXT,
    status TEXT,
    in_time TEXT,
    out_time TEXT,
    late_in TEXT,
    early_out TEXT,
    remarks TEXT,
    com_id NUMBER,
    weekend NUMBER,
    holiday NUMBER,
    duty_hours TEXT
);
CREATE TABLE t_holiday (
    id NUMBER PRIMARY KEY,
    holiday_date TEXT,
    is_recurring NUMBER
);
CREATE TABLE office_schedule (
    id NUMBER PRIMARY KEY,
    com_id NUMBER,
    location_id NUMBER,
    schedule_start_date TEXT,
    schedule_end_date TEXT,
    weekend1 TEXT,
    weekend2 TEXT
);
CREATE TABLE leave_types (
    lt_id NUMBER PRIMARY KEY,
    short_code TEXT
);
CREATE TABLE leave_request (
    id NUMBER PRIMARY KEY,
    empid NUMBER,
    leave_type TEXT,
    leave_status TEXT,
    l_start_date TEXT,
    l_end_date TEXT
);
CREATE TABLE leave_consumption (
    id NUMBER PRIMARY KEY,
    empid NUMBER,
    leave_id NUMBER,
    leave_type_id NUMBER,
    consumption_date TEXT,
    start_date TEXT,
    end_date TEXT
);
CREATE TABLE tour_req (
    id NUMBER PRIMARY KEY,
    empid NUMBER,
    tour_status TEXT,
    t_start_date TEXT,
    t_end_date TEXT
);
`);

// 4. Seed realistic 12-day period: 2026-08-01 (Sat) through 2026-08-12 (Wed)
// Branch 10 weekend = FRIDAY; Govt holiday = 2026-08-06 (Thu)
db.exec(`
INSERT INTO office_schedule VALUES (1, 1, 10, '2026-01-01', '2026-12-31', 'FRIDAY', NULL);
INSERT INTO t_holiday VALUES (1, '2026-08-06', 0);
INSERT INTO leave_types VALUES (1, 'CL');
INSERT INTO leave_types VALUES (2, 'EC');

-- 2026-08-01 (Sat): On time (07:58 AM), early out 15 min -> Present, NOT late, Early Out = 15
INSERT INTO attendance_details VALUES
  (1, 101, '2026-08-01', '2026-08-01 08:00', '2026-08-01 17:00', 'P', '2026-08-01 07:58', '2026-08-01 16:45', '0', '15', NULL, 1, 0, 0, '8:47');

-- 2026-08-02 (Sun): Within 10-min grace (08:10 AM, legacy late_in='10') -> MUST BE EXCLUDED (late_mins = 0)
INSERT INTO attendance_details VALUES
  (2, 101, '2026-08-02', '2026-08-02 08:00', '2026-08-02 17:00', 'P', '2026-08-02 08:10', '2026-08-02 17:30', '10', '0', NULL, 1, 0, 0, '9:20');

-- 2026-08-03 (Mon): 11 min late (08:11 AM, NULL late_in fallback from regular_in_time) -> INCLUDED, late_mins = 11
INSERT INTO attendance_details VALUES
  (3, 101, '2026-08-03', '2026-08-03 08:00', '2026-08-03 17:00', 'P', '2026-08-03 08:11', '2026-08-03 17:15', NULL, NULL, NULL, 1, 0, 0, NULL);

-- 2026-08-04 (Tue): 99 min late (09:39 AM to 05:52 PM, matching screenshot example) -> INCLUDED, late_mins = 99, duty = 08 : 13
-- Also add a duplicate non-P row on same day to verify ROW_NUMBER deduplication
INSERT INTO attendance_details VALUES
  (4, 101, '2026-08-04', '2026-08-04 08:00', '2026-08-04 17:00', 'P', '2026-08-04 09:39', '2026-08-04 17:52', '99', '0', NULL, 1, 0, 0, '8:13');
INSERT INTO attendance_details VALUES
  (5, 101, '2026-08-04', '2026-08-04 08:00', '2026-08-04 17:00', 'A', NULL, NULL, '0', '0', 'Absent', 1, 0, 0, NULL);

-- 2026-08-05 (Wed): Approved Leave (CL) while attendance_details says Absent -> classified as Leave
INSERT INTO attendance_details VALUES
  (6, 101, '2026-08-05', '2026-08-05 08:00', '2026-08-05 17:00', 'A', NULL, NULL, '0', '0', 'Absent', 1, 0, 0, NULL);
INSERT INTO leave_request VALUES (10, 101, '1', 'APPROVED', '2026-08-05', '2026-08-05');

-- 2026-08-06 (Thu): Govt Holiday (no attendance row) -> Holiday (H)
-- 2026-08-07 (Fri): Weekly Holiday, employee punched late at 10:00 AM with remark 'Weekly Holiday' -> Present, NOT counted as Late IN
INSERT INTO attendance_details VALUES
  (7, 101, '2026-08-07', '2026-08-07 08:00', '2026-08-07 17:00', 'P', '2026-08-07 10:00', '2026-08-07 15:00', '120', '120', 'Weekly Holiday', 1, 1, 0, '5:00');

-- 2026-08-08 (Sat): Approved Tour -> Tour (T)
INSERT INTO tour_req VALUES (20, 101, 'A', '2026-08-08', '2026-08-08');

-- 2026-08-09 (Sun): Absent (no attendance row, working day) -> Absent (A)

-- 2026-08-10 (Mon): Legacy HH:MI format late_in = '0:08' (8 min, <= 10 grace) -> EXCLUDED
INSERT INTO attendance_details VALUES
  (8, 101, '2026-08-10', '2026-08-10 08:00', '2026-08-10 17:00', 'P', '2026-08-10 08:08', '2026-08-10 17:10', '0:08', '0', NULL, 1, 0, 0, '9:02');

-- 2026-08-11 (Tue): HH:MI format late_in = '1:15' (75 min) AND early_out = '20' -> INCLUDED, late_mins = 75, early_mins = 20
INSERT INTO attendance_details VALUES
  (9, 101, '2026-08-11', '2026-08-11 08:00', '2026-08-11 17:00', 'P', '2026-08-11 09:15', '2026-08-11 16:40', '1:15', '20', 'Traffic jam', 1, 0, 0, '7:25');

-- 2026-08-12 (Wed): EL Encashment (EC) must NOT turn an Absent day into Leave
INSERT INTO leave_request VALUES (11, 101, '2', 'APPROVED', '2026-08-12', '2026-08-12');

-- Noise row for another employee/company (must never leak)
INSERT INTO attendance_details VALUES
  (99, 102, '2026-08-04', '2026-08-04 08:00', '2026-08-04 17:00', 'P', '2026-08-04 10:00', '2026-08-04 17:00', '120', '0', NULL, 2, 0, 0, '7:00');
`);

// 5. Execute extracted query
const rows = db.prepare(mainQuerySql).all({
    ':l_eff_from': '2026-08-01',
    ':l_eff_to': '2026-08-12',
    ':l_emp_id': 101,
    ':l_com_id': 1,
    ':l_emp_com_id': 1,
    ':l_emp_branch_id': 10,
    ':l_emp_join_date': '2025-01-01',
    ':l_emp_sep_date': null
});

assert.equal(rows.length, 12, 'Should evaluate all 12 calendar days in range');

// Accumulate summary just like the PL/SQL loop
const summary = { present: 0, leave: 0, absent: 0, tour: 0, holiday: 0, late: 0, early: 0 };
const lateRows = [];
for (const r of rows) {
    if (r.day_cat === 'P') summary.present++;
    else if (r.day_cat === 'L') summary.leave++;
    else if (r.day_cat === 'T') summary.tour++;
    else if (r.day_cat === 'A') summary.absent++;
    else if (r.day_cat === 'H') summary.holiday++;
    if (Number(r.early_mins || 0) > 0) summary.early++;
    if (Number(r.late_mins || 0) > 0) {
        summary.late++;
        lateRows.push(r);
    }
}

// Verify summary totals:
// Present (7): Aug 01, 02, 03, 04, 07 (holiday punch), 10, 11
// Leave   (1): Aug 05
// Holiday (1): Aug 06
// Tour    (1): Aug 08
// Absent  (2): Aug 09, Aug 12 (EC encashment excluded from Leave)
// EarlyOut(2): Aug 01 (15m), Aug 11 (20m) — Aug 07 holiday punch excluded
// Late IN (3): Aug 03 (11m), Aug 04 (99m), Aug 11 (75m) — Aug 02 (10m) & Aug 10 (8m) excluded by 10-min grace, Aug 07 excluded by holiday
assert.deepEqual(summary, {
    present: 7,
    leave: 1,
    absent: 2,
    tour: 1,
    holiday: 1,
    late: 3,
    early: 2
});

// Verify rendered late detail rows
assert.equal(lateRows.length, 3, 'Only days with Late IN > 10 min should be rendered');

assert.equal(lateRows[0].adate, '03 Aug 2026');
assert.equal(lateRows[0].aday, 'Monday');
assert.equal(lateRows[0].in_disp, '08:11 AM');
assert.equal(lateRows[0].out_disp, '05:15 PM');
assert.equal(lateRows[0].late_mins, 11);
assert.equal(lateRows[0].early_mins, 0);
assert.equal(lateRows[0].duty_disp, '09 : 04');

assert.equal(lateRows[1].adate, '04 Aug 2026');
assert.equal(lateRows[1].aday, 'Tuesday');
assert.equal(lateRows[1].day_cat, 'P');
assert.equal(lateRows[1].in_disp, '09:39 AM');
assert.equal(lateRows[1].out_disp, '05:52 PM');
assert.equal(lateRows[1].late_mins, 99);
assert.equal(lateRows[1].early_mins, 0);
assert.equal(lateRows[1].duty_disp, '08 : 13');

assert.equal(lateRows[2].adate, '11 Aug 2026');
assert.equal(lateRows[2].aday, 'Tuesday');
assert.equal(lateRows[2].late_mins, 75);
assert.equal(lateRows[2].early_mins, 20);
assert.equal(lateRows[2].duty_disp, '07 : 25');
assert.equal(lateRows[2].remarks, 'Traffic jam');

// Verify join_date bounding excludes pre-join dates without attendance rows
const boundedRows = db.prepare(mainQuerySql).all({
    ':l_eff_from': '2026-08-01',
    ':l_eff_to': '2026-08-12',
    ':l_emp_id': 101,
    ':l_com_id': 1,
    ':l_emp_com_id': 1,
    ':l_emp_branch_id': 10,
    ':l_emp_join_date': '2026-08-10',
    ':l_emp_sep_date': null
});
// Aug 01, 02, 03, 04, 05, 07 have attendance rows so kept; Aug 06, 08, 09 have no att row and are < join_date so excluded
assert.equal(boundedRows.length, 9, 'Pre-join dates without attendance rows should be excluded');

console.log(
    `OK: Page 437 Late Attendance Details checks passed (${reportSql.length} chars, ${lateRows.length} late rows verified).`
);
