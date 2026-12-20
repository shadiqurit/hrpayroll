// Offline verification for Page 449 Employee Leave Details Report SQL queries
// using Node 24's built-in node:sqlite against fixtures matching HRMS views
// (V_LEAVE_YEAR_BALANCE, V_EL_YEAR_BALANCE) and the reference report screenshot.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_449_leave_details_report.sql'), 'utf8');
const vLeaveYearBalSql = fs.readFileSync(path.join(root, 'V_LEAVE_YEAR_BALANCE.sql'), 'utf8');
const vElYearBalSql = fs.readFileSync(path.join(root, 'V_EL_YEAR_BALANCE.sql'), 'utf8');

const db = new DatabaseSync(':memory:');

// Oracle-compatible helper functions for SQLite
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
db.function('TRUNC', { varargs: true }, (val, fmt) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    const s = String(val).slice(0, 10);
    if (fmt === 'MM') return s.slice(0, 7) + '-01';
    if (fmt === 'YYYY') return s.slice(0, 4) + '-01-01';
    return s;
});
db.function('TO_NUMBER', val => (val == null ? null : Number(val)));
db.function('FLOOR', val => (val == null ? null : Math.floor(Number(val))));
db.function('REGEXP_LIKE', (str, pattern) => {
    if (str == null) return 0;
    return new RegExp(pattern).test(String(str)) ? 1 : 0;
});
db.function('REGEXP_SUBSTR', (str, pattern) => {
    if (str == null) return null;
    const m = String(str).match(new RegExp(pattern));
    return m ? m[0] : null;
});
db.function('TO_CHAR', { varargs: true }, (val, fmt) => {
    if (val == null) return null;
    const s = String(val).slice(0, 10);
    const [y, m, d] = s.split('-');
    if (fmt === 'Mon, YYYY') return `${MONTHS[Number(m) - 1]}, ${y}`;
    if (fmt === 'DD-Mon-YYYY') return `${d}-${MONTHS[Number(m) - 1]}-${y}`;
    return String(val);
});
db.function('EXTRACT_YEAR', val => (val == null ? null : Number(String(val).slice(0, 4))));
db.function('DATE_PLUS_1', val => {
    if (val == null) return null;
    const dt = new Date(String(val).slice(0, 10) + 'T00:00:00Z');
    dt.setUTCDate(dt.getUTCDate() + 1);
    return dt.toISOString().slice(0, 10);
});

function toSqlite(sql) {
    return sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/EXTRACT\s*\(\s*YEAR\s+FROM\s+([^)]+)\)/gi, 'EXTRACT_YEAR($1)')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(/\bl_as_on_date\s*\+\s*1\b/g, 'DATE_PLUS_1(:l_as_on_date)')
        .replace(/(?<!:)\b(l_emp_id|l_report_year|l_as_on_date)\b/g, ':$1')
        .replace(/\s+INTO\s+[\s\S]*?\s+FROM\b/i, ' FROM');
}

// Create HRMS-like tables
db.exec(`
CREATE TABLE employees (
    id INTEGER PRIMARY KEY,
    emp_id TEXT,
    empno TEXT,
    com_id INTEGER
);
CREATE TABLE v_emp (
    emp_id INTEGER PRIMARY KEY,
    ipi TEXT,
    fullname TEXT,
    department TEXT,
    designation TEXT,
    employment TEXT
);
CREATE TABLE leave_types (
    lt_id INTEGER PRIMARY KEY,
    short_code TEXT,
    leave_type_name TEXT,
    com_id INTEGER,
    active_flag TEXT
);
CREATE TABLE leave_allocation (
    allocation_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER,
    leave_type_id INTEGER,
    allocated_days REAL,
    allocation_year INTEGER,
    allocated_date TEXT,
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
CREATE TABLE hr_el_legacy_event (
    source_id INTEGER PRIMARY KEY,
    empid INTEGER,
    leave_type_id INTEGER,
    event_year INTEGER,
    event_date TEXT,
    end_date TEXT,
    event_kind TEXT,
    source_days REAL,
    adjustment_days REAL DEFAULT 0,
    active_flag TEXT DEFAULT 'Y'
);
CREATE TABLE attendance_details (
    attendance_id INTEGER PRIMARY KEY AUTOINCREMENT,
    emp_id INTEGER,
    attendance_date TEXT,
    status TEXT,
    late_in TEXT,
    remarks TEXT,
    weekend INTEGER DEFAULT 0,
    holiday INTEGER DEFAULT 0
);
`);

// Install real production views from repo
db.exec('CREATE VIEW v_leave_year_balance AS ' + toSqlite(vLeaveYearBalSql.split(/\bAS\s*\r?\n/)[1]));
const elViewBody = vElYearBalSql.split(/CREATE OR REPLACE VIEW HRMS\.v_el_balance/i)[0]
    .replace(/CREATE OR REPLACE VIEW HRMS\.v_el_year_balance AS/i, '');
db.exec('CREATE VIEW v_el_year_balance AS ' + toSqlite(elViewBody));

// Seed Leave Types
db.exec(`
INSERT INTO leave_types VALUES
  (1, 'EL', 'Earned Leave', NULL, 'Y'),
  (2, 'CL', 'Casual Leave', NULL, 'Y'),
  (3, 'SL', 'Sick Leave',   NULL, 'Y'),
  (4, 'RL', 'Recreation Leave', NULL, 'Y'),
  (5, 'EC', 'EL Encashment', NULL, 'Y');
`);

// ----------------------------------------------------------------------------
// Fixture 1: MD. SHADIQUR RAHMAN (exact match to uploaded reference screenshot)
// ----------------------------------------------------------------------------
db.exec(`
INSERT INTO employees VALUES (9129, 'IPI-009129', 'COM-0035', 1);
INSERT INTO v_emp VALUES (9129, 'IPI-009129', 'MD. SHADIQUR RAHMAN',
  'Information and Communication Technology', 'SENIOR EXECUTIVE', 'CONFIRMED');

-- EL allocations across 2024..2026 totaling 75 acquired
INSERT INTO leave_allocation(empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (9129, 1, 15, 2024, '2024-12-31', 1),
  (9129, 1, 30, 2025, '2025-12-31', 1),
  (9129, 1, 30, 2026, '2026-12-20', 1),
  -- 2026 CL=10, SL=14
  (9129, 2, 10, 2026, '2026-01-01', 1),
  (9129, 3, 14, 2026, '2026-01-01', 1);

-- 24 Leave Details rows matching the screenshot
INSERT INTO leave_consumption(empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id) VALUES
  (9129, 2, 2, '2026-11-23', '2026-11-23', '2026-11-24', 2026, 1),
  (9129, 3, 1, '2026-10-14', '2026-10-14', '2026-10-14', 2026, 1),
  (9129, 2, 1, '2026-08-30', '2026-08-30', '2026-08-30', 2026, 1),
  (9129, 2, 1, '2026-07-02', '2026-07-02', '2026-07-02', 2026, 1),
  (9129, 3, 1, '2026-05-07', '2026-05-07', '2026-05-07', 2026, 1),
  (9129, 2, 1, '2026-03-24', '2026-03-24', '2026-03-24', 2026, 1),
  (9129, 3, 1, '2026-03-03', '2026-03-03', '2026-03-03', 2026, 1),
  (9129, 2, 1, '2026-02-05', '2026-02-05', '2026-02-05', 2026, 1),
  (9129, 3, 1, '2026-01-28', '2026-01-28', '2026-01-28', 2026, 1),
  (9129, 1, 2, '2026-01-18', '2026-01-18', '2026-01-19', 2026, 1),
  (9129, 3, 1, '2025-10-22', '2025-10-22', '2025-10-22', 2025, 1),
  (9129, 2, 1, '2025-09-14', '2025-09-14', '2025-09-14', 2025, 1),
  (9129, 3, 2, '2025-07-22', '2025-07-22', '2025-07-23', 2025, 1),
  (9129, 2, 1, '2025-06-26', '2025-06-26', '2025-06-26', 2025, 1),
  (9129, 3, 1, '2025-05-29', '2025-05-29', '2025-05-29', 2025, 1),
  (9129, 3, 1, '2025-03-25', '2025-03-25', '2025-03-25', 2025, 1),
  (9129, 3, 1, '2025-02-26', '2025-02-26', '2025-02-26', 2025, 1),
  (9129, 3, 1, '2025-02-02', '2025-02-02', '2025-02-02', 2025, 1),
  (9129, 3, 1, '2025-01-07', '2025-01-07', '2025-01-07', 2025, 1),
  (9129, 3, 1, '2024-10-15', '2024-10-15', '2024-10-15', 2024, 1),
  (9129, 1, 5, '2024-09-14', '2024-09-14', '2024-09-18', 2024, 1),
  (9129, 3, 2, '2024-09-04', '2024-09-04', '2024-09-05', 2024, 1),
  (9129, 2, 1, '2024-08-17', '2024-08-17', '2024-08-17', 2024, 1),
  (9129, 2, 1, '2024-07-06', '2024-07-06', '2024-07-06', 2024, 1);
`);

// Seed 6 months with 3+ lates (Nov/Aug/Jul 2026 + Dec/Sep/Jun 2025) + noise rows
const lateMonths = ['2026-11', '2026-08', '2026-07', '2025-12', '2025-09', '2025-06'];
for (const ym of lateMonths) {
    db.prepare(`INSERT INTO attendance_details(emp_id, attendance_date, status, late_in, remarks, weekend, holiday)
                VALUES (9129, ?, 'P', '15', NULL, 0, 0),
                       (9129, ?, 'P', '22', NULL, 0, 0),
                       (9129, ?, 'P', '0:18', NULL, 0, 0)`)
      .run(`${ym}-02`, `${ym}-05`, `${ym}-10`);
}
// Noise rows that MUST NOT add late leave:
// - 2 lates in Oct 2026 (below 3)
// - duplicate row for same day in Nov 2026
// - non-numeric 'N/A', '0', NULL
// - weekend/holiday punch with late_in='40'
// - future date 2026-12-25
db.exec(`
INSERT INTO attendance_details(emp_id, attendance_date, status, late_in, remarks, weekend, holiday) VALUES
  (9129, '2026-10-01', 'P', '15', NULL, 0, 0),
  (9129, '2026-10-02', 'P', '20', NULL, 0, 0),
  (9129, '2026-10-03', 'P', '0',  NULL, 0, 0),
  (9129, '2026-10-04', 'P', 'N/A', NULL, 0, 0),
  (9129, '2026-10-05', 'P', NULL, NULL, 0, 0),
  (9129, '2026-10-06', 'P', '40', 'Weekly Holiday', 0, 0),
  (9129, '2026-10-07', 'P', '40', NULL, 1, 0),
  (9129, '2026-10-08', 'P', '40', NULL, 0, 1),
  (9129, '2026-11-02', 'P', '15', NULL, 0, 0),
  (9129, '2026-12-25', 'P', '30', NULL, 0, 0),
  (9129, '2026-12-26', 'P', '30', NULL, 0, 0),
  (9129, '2026-12-27', 'P', '30', NULL, 0, 0);
`);

// ----------------------------------------------------------------------------
// Fixture 2: Legacy EL Opening + Encashment + Native EC + Contractual RL
// ----------------------------------------------------------------------------
db.exec(`
INSERT INTO employees VALUES (808, 'IPI-000808', 'OLD-808', 1);
INSERT INTO v_emp VALUES (808, 'IPI-000808', 'LEGACY & CONTRACTUAL USER', 'HRD', 'MANAGER', 'CONTRACTUAL');
INSERT INTO leave_allocation(empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (808, 1, 30, 2025, '2025-12-31', 1),
  (808, 1, 24, 2026, '2026-12-15', 1),
  (808, 2, 10, 2026, '2026-01-01', 1),
  (808, 3, 14, 2026, '2026-01-01', 1),
  (808, 4, 15, 2026, '2026-06-30', 1);

-- Legacy opening adjustment (+30), legacy EL leave (5), legacy encashment (20), plus inactive row (must be ignored)
INSERT INTO hr_el_legacy_event VALUES
  (1, 808, 1, 2025, '2025-01-01', '2025-12-31', 'OPENING',    30,  30, 'Y'),
  (2, 808, 1, 2025, '2025-06-01', '2025-06-05', 'LEAVE',       5,   0, 'Y'),
  (3, 808, 1, 2025, '2025-08-01', '2025-08-20', 'ENCASHMENT', 20,   0, 'Y'),
  (4, 808, 1, 2025, '2025-09-01', '2025-09-10', 'LEAVE',      10,   0, 'N');

-- Native EC encashment (10) + native EL leave (2.5) posted AFTER 2026-12-15 as_of_date + RL taken (3.5)
INSERT INTO leave_consumption(empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id) VALUES
  (808, 5, 10,  '2026-05-01', '2026-05-01', '2026-05-10', 2026, 1),
  (808, 1, 2.5, '2026-12-18', '2026-12-18', '2026-12-20', 2026, 1),
  (808, 4, 3.5, '2026-07-01', '2026-07-04', '2026-07-04', 2026, 1);
`);

// ----------------------------------------------------------------------------
// Fixture 3: New employee with zero leave rows
// ----------------------------------------------------------------------------
db.exec(`
INSERT INTO employees VALUES (9999, 'IPI-009999', NULL, 1);
INSERT INTO v_emp VALUES (9999, 'IPI-009999', 'NEW JOINEE', 'Sales', 'OFFICER', 'PROBATION');
`);

// Extract actual SQL blocks directly from page_449_leave_details_report.sql
function extract(markerRegex) {
    const m = reportSql.match(markerRegex);
    assert.ok(m, `Failed to extract SQL matching ${markerRegex}`);
    return toSqlite(m[1]);
}

const qEmp          = extract(/FOR e IN \(\s*(SELECT v\.emp_id[\s\S]*?WHERE v\.emp_id = l_emp_id)\s*\) LOOP/);
const qCurYearLate  = extract(/(SELECT NVL\(SUM\(m\.late_leave_days\), 0\)[\s\S]*?\) m);/);
const qElAcq        = extract(/(SELECT NVL\(SUM\(y\.earned_days \+ y\.opening_adjustment\), 0\)[\s\S]*?AND y\.leave_year <= l_report_year);/);
const qElTaken      = extract(/(SELECT NVL\(SUM\(t\.taken_days\), 0\)[\s\S]*?\) t);/);
const qClSl         = extract(/(SELECT NVL\(SUM\(CASE WHEN UPPER\(TRIM\(lt\.short_code\)\) = 'CL'[\s\S]*?IN \('CL', 'SL'\));/);
const qOtherTypes   = extract(/FOR o IN \(\s*(SELECT UPPER\(TRIM\(lt\.short_code\)\) AS short_code[\s\S]*?ORDER BY MAX\(lt\.leave_type_name\))\s*\) LOOP/);
const qSettle       = extract(/FOR s IN \(\s*(SELECT settlement_date,[\s\S]*?ORDER BY settlement_date DESC, sort_id DESC)\s*\) LOOP/);
const qDetails      = extract(/FOR d IN \(\s*(SELECT start_date,[\s\S]*?ORDER BY start_date DESC, end_date DESC, sort_id DESC)\s*\) LOOP/);
const qLateAll      = extract(/FOR lt_rec IN \(\s*(SELECT TRUNC\(ad\.attendance_date, 'MM'\) AS month_start,[\s\S]*?ORDER BY TRUNC\(ad\.attendance_date, 'MM'\) DESC)\s*\) LOOP/);

function runReport(empId, asOnDate = '2026-12-20') {
    const p = { l_emp_id: empId, l_report_year: Number(asOnDate.slice(0, 4)), l_as_on_date: asOnDate };
    const emp = db.prepare(qEmp).get({ l_emp_id: empId });
    const curYearLate = Object.values(db.prepare(qCurYearLate).get({ l_emp_id: empId, l_as_on_date: asOnDate }))[0];
    const elAcq = Object.values(db.prepare(qElAcq).get({ l_emp_id: empId, l_report_year: p.l_report_year }))[0];
    const elTaken = Object.values(db.prepare(qElTaken).get({ l_emp_id: empId, l_report_year: p.l_report_year }))[0];
    const [clAcq, clConsumed, slAcq, slTaken] = Object.values(
        db.prepare(qClSl).get({ l_emp_id: empId, l_report_year: p.l_report_year })
    );
    const others = db.prepare(qOtherTypes).all({ l_emp_id: empId, l_report_year: p.l_report_year });
    const settlements = db.prepare(qSettle).all({ l_emp_id: empId });
    const details = db.prepare(qDetails).all({ l_emp_id: empId });
    const lateRows = db.prepare(qLateAll).all({ l_emp_id: empId, l_as_on_date: asOnDate });

    return {
        emp,
        summary: {
            EL: { acquired: elAcq, taken: elTaken, available: elAcq - elTaken },
            CL: { acquired: clAcq, taken: clConsumed + curYearLate, available: clAcq - (clConsumed + curYearLate) },
            SL: { acquired: slAcq, taken: slTaken, available: slAcq - slTaken },
            others,
        },
        settlements,
        details,
        lateRows,
    };
}

// --- Verify Fixture 1 (Screenshot match) ---
const r1 = runReport(9129);
assert.equal(r1.emp.ipi, 'IPI-009129');
assert.equal(r1.emp.emp_old, 'COM-0035');
assert.deepEqual(r1.summary.EL, { acquired: 75, taken: 7, available: 68 });
assert.deepEqual(r1.summary.CL, { acquired: 10, taken: 9, available: 1 });
assert.deepEqual(r1.summary.SL, { acquired: 14, taken: 4, available: 10 });
assert.equal(r1.summary.others.length, 0);
assert.equal(r1.settlements.length, 0);
assert.equal(r1.details.length, 24);
assert.equal(r1.details[0].start_date, '2026-11-23');
assert.equal(r1.details[0].leave_type_label, 'Casual');
assert.equal(r1.details[23].start_date, '2024-07-06');
assert.deepEqual(
    r1.lateRows.map(x => [x.month_label, x.leave_days, x.leave_type_label]),
    [
        ['Nov, 2026', 1, 'Casual'],
        ['Aug, 2026', 1, 'Casual'],
        ['Jul, 2026', 1, 'Casual'],
        ['Dec, 2025', 1, 'Casual'],
        ['Sep, 2025', 1, 'Casual'],
        ['Jun, 2025', 1, 'Casual'],
    ]
);

// --- Verify Fixture 2 (Legacy Opening + Encashment + Post-cutoff EL + RL) ---
const r2 = runReport(808);
// EL Acquired: 30 (2025 earned) + 30 (opening_adj) + 24 (2026 earned) = 84
// EL Taken: 5 (legacy leave) + 20 (legacy encash) + 10 (native EC) + 2.5 (native EL after as_of_date) = 37.5
// EL Available: 84 - 37.5 = 46.5
assert.deepEqual(r2.summary.EL, { acquired: 84, taken: 37.5, available: 46.5 });
assert.equal(r2.summary.others.length, 1);
assert.equal(r2.summary.others[0].short_code, 'RL');
assert.equal(r2.summary.others[0].acquired_days, 15);
assert.equal(r2.summary.others[0].taken_days, 3.5);
assert.equal(r2.summary.others[0].available_days, 11.5);
assert.deepEqual(
    r2.settlements.map(s => [s.settlement_date, s.total_days]),
    [
        ['2026-05-01', 10],
        ['2025-08-01', 20],
    ]
);
// Leave details excludes EC, includes native EL, native RL, and active legacy EL LEAVE (excludes inactive)
assert.deepEqual(
    r2.details.map(d => [d.start_date, d.days, d.leave_type_label]),
    [
        ['2026-12-18', 2.5, 'Earned'],
        ['2026-07-04', 3.5, 'Recreation'],
        ['2025-06-01', 5,   'Earned'],
    ]
);

// --- Verify Fixture 3 (New employee with zero leave rows) ---
const r3 = runReport(9999);
assert.equal(r3.emp.emp_old, null);
assert.deepEqual(r3.summary.EL, { acquired: 0, taken: 0, available: 0 });
assert.deepEqual(r3.summary.CL, { acquired: 0, taken: 0, available: 0 });
assert.deepEqual(r3.summary.SL, { acquired: 0, taken: 0, available: 0 });
assert.equal(r3.summary.others.length, 0);
assert.equal(r3.settlements.length, 0);
assert.equal(r3.details.length, 0);
assert.equal(r3.lateRows.length, 0);

console.log('PASS: All Page 449 Employee Leave Details Report SQL checks passed.');
