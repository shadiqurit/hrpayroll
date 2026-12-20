// Offline verification for LEAVE_FOR_LATE monthly generation (CL -> EL -> LWP waterfall),
// manual adjustment/cancellation protection, LWP salary adjustment calculation,
// and Page 449 Employee Leave Details Report SQL queries using Node 24's node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_449_leave_details_report.sql'), 'utf8');
const pkgSql = fs.readFileSync(path.join(root, 'PKG_LEAVE_FOR_LATE.sql'), 'utf8');
const vLeaveYearBalSql = fs.readFileSync(path.join(root, 'V_LEAVE_YEAR_BALANCE.sql'), 'utf8');
const vElYearBalSql = fs.readFileSync(path.join(root, 'V_EL_YEAR_BALANCE.sql'), 'utf8');

const db = new DatabaseSync(':memory:');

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
db.function('REGEXP_LIKE', (str, pattern) => (str == null ? 0 : (new RegExp(pattern).test(String(str)) ? 1 : 0)));
db.function('REGEXP_SUBSTR', (str, pattern) => {
    if (str == null) return null;
    const m = String(str).match(new RegExp(pattern));
    return m ? m[0] : null;
});
db.function('TO_DATE', (val, fmt) => {
    if (val == null) return null;
    const s = String(val);
    if (fmt === 'YYYYMMDD') return `${s.slice(0, 4)}-${s.slice(4, 6)}-${s.slice(6, 8)}`;
    return s.slice(0, 10);
});
db.function('TO_CHAR', { varargs: true }, (val, fmt) => {
    if (val == null) return null;
    if (!fmt) return String(val);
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

db.function('LEAST', { varargs: true }, (...args) => Math.min(...args.map(Number)));
db.function('GREATEST', { varargs: true }, (...args) => Math.max(...args.map(Number)));

function toSqlite(sql) {
    let out = sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/\bSYSDATE\b/g, 'CURRENT_TIMESTAMP')
        .replace(/CAST\s*\(\s*NULL\s+AS\s+NUMBER\s*\(\s*\d+\s*\)\s*\)/gi, 'NULL')
        .replace(/EXTRACT\s*\(\s*YEAR\s+FROM\s+([^)]+)\)/gi, 'EXTRACT_YEAR($1)')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(/\bl_month_end\s*\+\s*1\b/g, 'DATE_PLUS_1(:l_month_end)')
        .replace(/(?<!:)\b(l_emp_id|l_report_year|l_year|l_month_start|l_month_end|l_overwrite|p_deduct_month|p_com_id|p_empid|p_actor_id)\b/g, ':$1');
    if (/^\s*SELECT\b/i.test(out)) {
        out = out.replace(/\s+INTO\s+[\s\S]*?\s+FROM\b/i, ' FROM');
    }
    return out;
}

db.exec(`
CREATE TABLE employees (id INTEGER PRIMARY KEY, emp_id TEXT, empno TEXT, com_id INTEGER, status INTEGER DEFAULT 1);
CREATE TABLE v_emp (emp_id INTEGER PRIMARY KEY, ipi TEXT, fullname TEXT, department TEXT, designation TEXT, employment TEXT);
CREATE TABLE leave_types (lt_id INTEGER PRIMARY KEY, short_code TEXT, leave_type_name TEXT, com_id INTEGER, active_flag TEXT);
CREATE TABLE leave_allocation (allocation_id INTEGER PRIMARY KEY AUTOINCREMENT, empid INTEGER, leave_type_id INTEGER, allocated_days REAL, allocation_year INTEGER, allocated_date TEXT, com_id INTEGER);
CREATE TABLE leave_consumption (consumption_id INTEGER PRIMARY KEY AUTOINCREMENT, leave_id INTEGER, empid INTEGER, leave_type_id INTEGER, consumed_days REAL, consumption_date TEXT, start_date TEXT, end_date TEXT, consum_year INTEGER, com_id INTEGER);
CREATE TABLE hr_el_legacy_event (source_id INTEGER PRIMARY KEY, empid INTEGER, leave_type_id INTEGER, event_year INTEGER, event_date TEXT, end_date TEXT, event_kind TEXT, source_days REAL, adjustment_days REAL DEFAULT 0, active_flag TEXT DEFAULT 'Y');
CREATE TABLE attendance_details (attendance_id INTEGER PRIMARY KEY AUTOINCREMENT, emp_id INTEGER, attendance_date TEXT, status TEXT, late_in TEXT, remarks TEXT, weekend INTEGER DEFAULT 0, holiday INTEGER DEFAULT 0);
CREATE TABLE leave_for_late (
    lfl_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    com_id INTEGER,
    deduct_month INTEGER NOT NULL,
    deduct_year INTEGER NOT NULL,
    late_count INTEGER DEFAULT 0 NOT NULL,
    calc_days INTEGER DEFAULT 0 NOT NULL,
    leave_type TEXT NOT NULL CHECK (leave_type IN ('CL','EL','LWP')),
    leave_type_id INTEGER,
    deduct_days REAL NOT NULL CHECK (deduct_days >= 0),
    salary_month INTEGER,
    lwp_amount REAL,
    lwp_posted_yn TEXT DEFAULT 'N' NOT NULL,
    msa_id INTEGER,
    is_adjusted TEXT DEFAULT 'N' NOT NULL,
    status TEXT DEFAULT 'POSTED' NOT NULL CHECK (status IN ('POSTED','ADJUSTED','CANCELLED')),
    remarks TEXT,
    ent_by INTEGER,
    ent_date TEXT,
    UNIQUE (empid, deduct_month, leave_type)
);
CREATE TABLE allowance_head (head_id INTEGER PRIMARY KEY, head_code TEXT, head_name TEXT, head_type TEXT);
CREATE TABLE emp_salary_structure (employee_id INTEGER, slno INTEGER, headcode TEXT, amount REAL);
CREATE TABLE monthly_salary (ms_id INTEGER PRIMARY KEY AUTOINCREMENT, employee_id INTEGER, salary_month INTEGER, status TEXT DEFAULT 'DRAFT');
CREATE TABLE monthly_salary_adjustment (msa_id INTEGER PRIMARY KEY AUTOINCREMENT, employee_id INTEGER, salary_month INTEGER, headcode TEXT, head_name TEXT, head_type TEXT, amount REAL, remarks TEXT);
`);

db.exec('CREATE VIEW v_leave_year_balance AS ' + toSqlite(vLeaveYearBalSql.split(/\bAS\s*\r?\n/)[1]));
const elViewBody = vElYearBalSql.split(/CREATE OR REPLACE VIEW HRMS\.v_el_balance/i)[0]
    .replace(/CREATE OR REPLACE VIEW HRMS\.v_el_year_balance AS/i, '');
db.exec('CREATE VIEW v_el_year_balance AS ' + toSqlite(elViewBody));

db.exec(`
INSERT INTO leave_types VALUES
  (1, 'EL', 'Earned Leave', NULL, 'Y'),
  (2, 'CL', 'Casual Leave', NULL, 'Y'),
  (3, 'SL', 'Sick Leave',   NULL, 'Y'),
  (4, 'RL', 'Recreation Leave', NULL, 'Y'),
  (5, 'EC', 'EL Encashment', NULL, 'Y');
INSERT INTO allowance_head VALUES (1, '01', 'Basic', 'EARNING'), (2, '02', 'House Rent', 'EARNING'), (3, '09', 'PF', 'DEDUCTION');
`);

// Extract actual set-based DELETE and INSERT statements directly from PKG_LEAVE_FOR_LATE.sql
function extractFrom(src, regex) {
    const m = src.match(regex);
    assert.ok(m, `Failed to extract SQL matching ${regex}`);
    return toSqlite(m[1]);
}

const pkgDeleteSql = extractFrom(pkgSql, /(DELETE FROM HRMS\.leave_for_late t[\s\S]*?\)\s*\));/)
    .replace(/^DELETE FROM leave_for_late t\b/, 'DELETE FROM leave_for_late AS t');
const rawInsertSql = extractFrom(pkgSql, /(INSERT INTO HRMS\.leave_for_late \([\s\S]*?WHERE w\.lwp_take > 0);/);
// SQLite puts WITH before INSERT INTO, whereas Oracle puts WITH after INSERT INTO (...)
const insSplit = rawInsertSql.match(/^(INSERT INTO leave_for_late \([\s\S]*?\))\s+(WITH [\s\S]*?)\s+(SELECT w\.empid[\s\S]*)$/);
assert.ok(insSplit, 'Failed to reorder WITH clause for SQLite INSERT');
const pkgInsertSql = `${insSplit[2]}\n${insSplit[1]}\n${insSplit[3]}`;

function monthBounds(yyyymm) {
    const y = Math.floor(yyyymm / 100);
    const m = yyyymm % 100;
    const start = `${y}-${String(m).padStart(2, '0')}-01`;
    const endDate = new Date(Date.UTC(y, m, 0));
    const end = endDate.toISOString().slice(0, 10);
    return { y, start, end, daysInMonth: endDate.getUTCDate() };
}

function generateMonth(deductMonth, overwriteAdjusted = 0, comId = null, empId = null) {
    const { y, start, end } = monthBounds(deductMonth);
    db.prepare(pkgDeleteSql).run({
        p_deduct_month: deductMonth,
        p_empid: empId,
        p_com_id: comId,
        l_overwrite: overwriteAdjusted,
    });
    db.prepare(pkgInsertSql).run({
        p_deduct_month: deductMonth,
        p_empid: empId,
        p_com_id: comId,
        p_actor_id: 1,
        l_overwrite: overwriteAdjusted,
        l_month_start: start,
        l_month_end: end,
        l_year: y,
    });
}

// ----------------------------------------------------------------------------
// Seed Fixtures
// ----------------------------------------------------------------------------
// Emp 9129: Reference screenshot (CL=10, regular CL=6, 3 CL late in 2026 => CL 10/9/1, EL 75/7/68, SL 14/4/10)
db.exec(`
INSERT INTO employees VALUES (9129, 'IPI-009129', 'COM-0035', 1, 1);
INSERT INTO v_emp VALUES (9129, 'IPI-009129', 'MD. SHADIQUR RAHMAN', 'ICT', 'SENIOR EXECUTIVE', 'CONFIRMED');
INSERT INTO leave_allocation(empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (9129, 1, 15, 2024, '2024-12-31', 1), (9129, 1, 30, 2025, '2025-12-31', 1), (9129, 1, 30, 2026, '2026-12-20', 1),
  (9129, 2, 10, 2025, '2025-01-01', 1), (9129, 2, 10, 2026, '2026-01-01', 1), (9129, 3, 14, 2026, '2026-01-01', 1);
INSERT INTO leave_consumption(empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id) VALUES
  (9129, 2, 6, '2026-07-02', '2026-07-02', '2026-07-07', 2026, 1),
  (9129, 3, 4, '2026-05-07', '2026-05-07', '2026-05-10', 2026, 1),
  (9129, 1, 2, '2026-01-18', '2026-01-18', '2026-01-19', 2026, 1),
  (9129, 1, 5, '2024-09-14', '2024-09-14', '2024-09-18', 2024, 1);
`);
for (const ym of ['2025-06', '2025-09', '2025-12', '2026-07', '2026-08', '2026-11']) {
    db.prepare(`INSERT INTO attendance_details(emp_id, attendance_date, status, late_in, weekend, holiday)
                VALUES (9129, ?, 'P', '15', 0, 0), (9129, ?, 'P', '20', 0, 0), (9129, ?, 'P', '0:18', 0, 0)`)
      .run(`${ym}-02`, `${ym}-05`, `${ym}-10`);
}

// Emp 5001: Waterfall test! CL avail = 1, EL avail = 1.5, Gross Salary = 30000
// Whole-day deduction rule: only full integer days are deducted from each bucket!
// In 202611: 9 late days => 3 penalty days => CL=1, EL=1 (leaving 0.5 EL untouched), LWP=1!
// In 202612: 3 late days => 1 penalty day  => CL=0, EL=0.5 (<1 full day) => pure LWP=1!
db.exec(`
INSERT INTO employees VALUES (5001, 'IPI-005001', 'OLD-5001', 1, 1);
INSERT INTO v_emp VALUES (5001, 'IPI-005001', 'WATERFALL TEST EMP', 'Ops', 'OFFICER', 'CONFIRMED');
INSERT INTO leave_allocation(empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (5001, 2, 10, 2026, '2026-01-01', 1),
  (5001, 3, 14, 2026, '2026-01-01', 1),
  (5001, 1, 10, 2026, '2026-12-20', 1);
INSERT INTO leave_consumption(empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, consum_year, com_id) VALUES
  (5001, 2, 9,   '2026-04-01', '2026-04-01', '2026-04-09', 2026, 1),
  (5001, 1, 8.5, '2026-05-01', '2026-05-01', '2026-05-09', 2026, 1);
INSERT INTO emp_salary_structure VALUES (5001, 1, '01', 20000), (5001, 2, '02', 10000), (5001, 3, '09', 2000);
`);
for (let d = 1; d <= 9; d++) {
    db.prepare(`INSERT INTO attendance_details(emp_id, attendance_date, status, late_in, weekend, holiday) VALUES (5001, ?, 'P', '25', 0, 0)`)
      .run(`2026-11-${String(d).padStart(2, '0')}`);
}
for (let d = 1; d <= 3; d++) {
    db.prepare(`INSERT INTO attendance_details(emp_id, attendance_date, status, late_in, weekend, holiday) VALUES (5001, ?, 'P', '15', 0, 0)`)
      .run(`2026-12-${String(d).padStart(2, '0')}`);
}

// Run monthly generation across months
for (const m of [202506, 202509, 202512, 202607, 202608, 202611, 202612]) {
    generateMonth(m);
}
// Re-run 202611 idempotently (must NOT double-deduct or alter splits!)
generateMonth(202611);

// Verify Emp 5001 waterfall splits in 202611 & 202612 (all whole-number days)
const lfl5001 = db.prepare(`SELECT deduct_month, leave_type, deduct_days, salary_month FROM leave_for_late WHERE empid=5001 ORDER BY deduct_month, CASE leave_type WHEN 'CL' THEN 1 WHEN 'EL' THEN 2 ELSE 3 END`).all().map(r => ({ ...r }));
assert.deepEqual(lfl5001, [
    { deduct_month: 202611, leave_type: 'CL',  deduct_days: 1, salary_month: null },
    { deduct_month: 202611, leave_type: 'EL',  deduct_days: 1, salary_month: null },
    { deduct_month: 202611, leave_type: 'LWP', deduct_days: 1, salary_month: 202611 },
    { deduct_month: 202612, leave_type: 'LWP', deduct_days: 1, salary_month: 202612 },
]);

// Test HR manual adjustment protection: shift 202611 LWP salary_month to 202612 & mark ADJUSTED
db.prepare(`UPDATE leave_for_late SET salary_month=202612, is_adjusted='Y', status='ADJUSTED' WHERE empid=5001 AND deduct_month=202611 AND leave_type='LWP'`).run();
// Re-running 202611 with default overwrite=0 must preserve HR adjustment!
generateMonth(202611, 0);
const adjCheck = { ...db.prepare(`SELECT salary_month, status, is_adjusted FROM leave_for_late WHERE empid=5001 AND deduct_month=202611 AND leave_type='LWP'`).get() };
assert.deepEqual(adjCheck, { salary_month: 202612, status: 'ADJUSTED', is_adjusted: 'Y' });

// ----------------------------------------------------------------------------
// Verify Page 449 Report SQL Queries reading directly from LEAVE_FOR_LATE
// ----------------------------------------------------------------------------
const qEmp        = extractFrom(reportSql, /FOR e IN \(\s*(SELECT v\.emp_id[\s\S]*?WHERE v\.emp_id = l_emp_id)\s*\) LOOP/);
const qLateTotals = extractFrom(reportSql, /(SELECT NVL\(SUM\(CASE WHEN lfl\.leave_type = 'EL'[\s\S]*?AND lfl\.status <> 'CANCELLED');/);
const qElAcq      = extractFrom(reportSql, /(SELECT NVL\(SUM\(y\.earned_days \+ y\.opening_adjustment\), 0\)[\s\S]*?AND y\.leave_year <= l_report_year);/);
const qElBase     = extractFrom(reportSql, /(SELECT NVL\(SUM\(t\.taken_days\), 0\)[\s\S]*?\) t);/);
const qClSl       = extractFrom(reportSql, /(SELECT NVL\(SUM\(CASE WHEN UPPER\(TRIM\(lt\.short_code\)\) = 'CL'[\s\S]*?IN \('CL', 'SL'\));/);
const qOtherTypes = extractFrom(reportSql, /FOR o IN \(\s*(SELECT UPPER\(TRIM\(lt\.short_code\)\) AS short_code[\s\S]*?ORDER BY MAX\(lt\.leave_type_name\))\s*\) LOOP/);
const qSettle     = extractFrom(reportSql, /FOR s IN \(\s*(SELECT settlement_date,[\s\S]*?ORDER BY settlement_date DESC, sort_id DESC)\s*\) LOOP/);
const qDetails    = extractFrom(reportSql, /FOR d IN \(\s*(SELECT start_date,[\s\S]*?ORDER BY start_date DESC, end_date DESC, sort_id DESC)\s*\) LOOP/);
const qLateRows   = extractFrom(reportSql, /FOR lt_rec IN \(\s*(SELECT lfl\.deduct_month,[\s\S]*?CASE lfl\.leave_type WHEN 'CL' THEN 1 WHEN 'EL' THEN 2 ELSE 3 END)\s*\) LOOP/);

function runPage449(empId, year = 2026) {
    const emp = db.prepare(qEmp).get({ l_emp_id: empId });
    const [lateEl, lateCl, lateLwp] = Object.values(db.prepare(qLateTotals).get({ l_emp_id: empId, l_report_year: year }));
    const elAcq = Object.values(db.prepare(qElAcq).get({ l_emp_id: empId, l_report_year: year }))[0];
    const elBase = Object.values(db.prepare(qElBase).get({ l_emp_id: empId, l_report_year: year }))[0];
    const [clAcq, clBase, slAcq, slTaken] = Object.values(db.prepare(qClSl).get({ l_emp_id: empId, l_report_year: year }));
    const others = db.prepare(qOtherTypes).all({ l_emp_id: empId, l_report_year: year });
    const settlements = db.prepare(qSettle).all({ l_emp_id: empId });
    const details = db.prepare(qDetails).all({ l_emp_id: empId });
    const lateRows = db.prepare(qLateRows).all({ l_emp_id: empId });
    return {
        emp,
        summary: {
            EL:  { acquired: elAcq, taken: elBase + lateEl, available: elAcq - (elBase + lateEl) },
            CL:  { acquired: clAcq, taken: clBase + lateCl, available: clAcq - (clBase + lateCl) },
            SL:  { acquired: slAcq, taken: slTaken, available: slAcq - slTaken },
            LWP: lateLwp,
            others,
        },
        settlements,
        details,
        lateRows,
    };
}

// Verify Emp 9129 on Page 449 (exact screenshot totals)
const r9129 = runPage449(9129);
assert.deepEqual(r9129.summary.EL, { acquired: 75, taken: 7, available: 68 });
assert.deepEqual(r9129.summary.CL, { acquired: 10, taken: 9, available: 1 });
assert.deepEqual(r9129.summary.SL, { acquired: 14, taken: 4, available: 10 });
assert.equal(r9129.summary.LWP, 0);
assert.deepEqual(
    r9129.lateRows.map(r => [r.month_label, r.leave_days, r.leave_type_label]),
    [
        ['Nov, 2026', 1, 'Casual'],
        ['Aug, 2026', 1, 'Casual'],
        ['Jul, 2026', 1, 'Casual'],
        ['Dec, 2025', 1, 'Casual'],
        ['Sep, 2025', 1, 'Casual'],
        ['Jun, 2025', 1, 'Casual'],
    ]
);

// Verify Emp 5001 on Page 449 (CL exhausted -> EL whole-day cap -> LWP with shifted salary month!)
const r5001 = runPage449(5001);
assert.deepEqual(r5001.summary.CL, { acquired: 10, taken: 10, available: 0 });
assert.deepEqual(r5001.summary.EL, { acquired: 10, taken: 9.5, available: 0.5 });
assert.equal(r5001.summary.LWP, 2);
assert.deepEqual(
    r5001.lateRows.map(r => [r.month_label, r.leave_days, r.leave_type_label]),
    [
        ['Dec, 2026', 1, 'LWP'],
        ['Nov, 2026', 1, 'Casual'],
        ['Nov, 2026', 1, 'Earned'],
        ['Nov, 2026', 1, 'LWP (Sal: Dec, 2026)'],
    ]
);

// Verify cancelling a record removes it from Page 449 and restores balance
db.prepare(`UPDATE leave_for_late SET status='CANCELLED', is_adjusted='Y' WHERE empid=5001 AND deduct_month=202612 AND leave_type='LWP'`).run();
const r5001AfterCancel = runPage449(5001);
assert.equal(r5001AfterCancel.summary.LWP, 1);
assert.equal(r5001AfterCancel.lateRows.length, 3);

console.log('PASS: All LEAVE_FOR_LATE waterfall, adjustment, and Page 449 report SQL checks passed.');
