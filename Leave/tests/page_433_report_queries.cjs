// Offline verification for Oracle APEX Page 433 - Leave Application Details Report
// Tests the ACTUAL SQL queries extracted from page_433_leave_application_report.sql
// using Node 24's built-in node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_433_leave_application_report.sql'), 'utf8');

const db = new DatabaseSync(':memory:');

const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

db.function('TRUNC', { varargs: true }, (val) => {
    if (val == null) return null;
    if (typeof val === 'number') return Math.trunc(val);
    return String(val).slice(0, 10);
});
db.function('TO_NUMBER', (val) => (val == null ? null : Number(val)));
db.function('TO_CHAR', { varargs: true }, (val, fmt) => {
    if (val == null) return null;
    if (!fmt) return String(val);
    const s = String(val).slice(0, 10);
    const [y, m, d] = s.split('-');
    if (fmt === 'YYYYMM') return `${y}${m}`;
    if (fmt === 'DD-MON-YYYY') return `${d}-${MONTHS[Number(m) - 1]}-${y}`;
    if (fmt === 'DD-MON-RR') return `${d}-${MONTHS[Number(m) - 1]}-${y.slice(2)}`;
    return String(val);
});
db.function('EXTRACT_YEAR', (val) => (val == null ? null : Number(String(val).slice(0, 4))));
db.function('INITCAP', (val) => {
    if (val == null) return null;
    return String(val).replace(/\b\w/g, (c) => c.toUpperCase());
});

function toSqlite(sql) {
    let out = sql
        .replace(/\bHRMS\./g, '')
        .replace(/\bNVL\(/g, 'IFNULL(')
        .replace(/\bFROM\s+dual\b/gi, '')
        .replace(/EXTRACT\s*\(\s*YEAR\s+FROM\s+([^)]+)\)/gi, 'EXTRACT_YEAR($1)')
        .replace(/,\s*'NLS_DATE_LANGUAGE=ENGLISH'/gi, '')
        .replace(
            /(?<!:)\b(l_leave_id|l_emp_id|l_app_year|l_app_short_code|l_app_type_name|l_app_days|l_app_status|l_app_start_date|l_app_end_date|l_app_start_yyyymm|l_self_cons_id|l_ref_cutoff_date)\b/g,
            ':$1'
        );
    return out;
}

function extractCursorSql(src, markerStart, markerEnd) {
    const idx1 = src.indexOf(markerStart);
    assert.notEqual(idx1, -1, `Could not find start marker: ${markerStart}`);
    const idx2 = src.indexOf(markerEnd, idx1);
    assert.notEqual(idx2, -1, `Could not find end marker: ${markerEnd}`);
    return toSqlite(src.slice(idx1, idx2));
}

// Guard against Oracle APEX PL/SQL Dynamic Content 32,767-char limit
assert.ok(
    reportSql.length <= 30000,
    `Page 433 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
// Guard against #divToPrint CSS selector trap (innerHTML printing strips outer #divToPrint)
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target an inner class (.p433), never #divToPrint, so innerHTML printing keeps borders/styles'
);

// Extract the actual Leave Balance SQL query from page_433_leave_application_report.sql
const balanceQuerySql = extractCursorSql(
    reportSql,
    'WITH alloc_curr AS (',
    '\n    ) LOOP\n        l_bal_cnt'
);

// Extract the actual legacy unlinked consumption matcher from page_433_leave_application_report.sql
const legacySelfQuerySql = extractCursorSql(
    reportSql,
    'SELECT lc.consumption_id,\n                   TRUNC(NVL(lc.consumption_date, lc.ent_date)) AS cons_date',
    '\n        ) LOOP\n            l_self_cons_id'
);

// Extract the actual Action Taken query from page_433_leave_application_report.sql
const actionQuerySql = extractCursorSql(
    reportSql,
    'SELECT h.id, h.approver_level,',
    '\n    ) LOOP\n        l_act_cnt'
);

// Schema setup matching HRMS tables
db.exec(`
CREATE TABLE employees (
    id INTEGER PRIMARY KEY,
    emp_id TEXT,
    f_name TEXT,
    l_name TEXT,
    com_id INTEGER,
    join_date TEXT,
    status INTEGER DEFAULT 1
);
CREATE TABLE v_emp (
    emp_id INTEGER PRIMARY KEY,
    ipi TEXT,
    fullname TEXT,
    designation TEXT,
    department TEXT,
    join_date TEXT,
    jobloc TEXT
);
CREATE TABLE leave_types (
    lt_id INTEGER PRIMARY KEY,
    short_code TEXT,
    leave_type_name TEXT,
    com_id INTEGER,
    active_flag TEXT DEFAULT 'Y'
);
CREATE TABLE leave_allocation (
    allocation_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    leave_type_id INTEGER NOT NULL,
    allocated_days REAL NOT NULL,
    allocation_year INTEGER NOT NULL,
    allocated_date TEXT,
    com_id INTEGER
);
CREATE TABLE leave_request (
    leave_id INTEGER PRIMARY KEY,
    empid INTEGER NOT NULL,
    leave_type TEXT NOT NULL,
    applied_date TEXT,
    l_start_date TEXT NOT NULL,
    l_end_date TEXT NOT NULL,
    proposed_days REAL NOT NULL,
    leave_status TEXT DEFAULT 'P',
    request_status TEXT DEFAULT 'D',
    leave_purpose TEXT,
    leave_address TEXT,
    comments TEXT,
    ent_date TEXT,
    upd_date TEXT
);
CREATE TABLE leave_consumption (
    consumption_id INTEGER PRIMARY KEY,
    leave_id INTEGER,
    empid INTEGER NOT NULL,
    leave_type_id INTEGER NOT NULL,
    consumed_days REAL NOT NULL,
    consumption_date TEXT,
    start_date TEXT,
    end_date TEXT,
    ent_date TEXT,
    consum_year INTEGER,
    com_id INTEGER
);
CREATE TABLE hr_el_legacy_event (
    source_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    event_year INTEGER NOT NULL,
    event_date TEXT NOT NULL,
    event_kind TEXT NOT NULL,
    source_days REAL DEFAULT 0,
    adjustment_days REAL DEFAULT 0,
    active_flag TEXT DEFAULT 'Y'
);
CREATE TABLE leave_for_late (
    lfl_id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER NOT NULL,
    deduct_month INTEGER NOT NULL,
    deduct_year INTEGER NOT NULL,
    leave_type TEXT NOT NULL,
    deduct_days REAL NOT NULL,
    status TEXT DEFAULT 'POSTED',
    ent_date TEXT
);
CREATE TABLE leave_app_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    leave_id INTEGER NOT NULL,
    approver_level TEXT NOT NULL,
    approver_id INTEGER NOT NULL,
    approval_date TEXT,
    approval_status TEXT NOT NULL,
    comments TEXT,
    com_id INTEGER
);
`);

// Seed reference leave types (including company-specific CL to test code-based grouping)
db.exec(`
INSERT INTO leave_types VALUES
  (1,  'EL', 'Earned Leave',     NULL, 'Y'),
  (2,  'CL', 'Casual Leave',     NULL, 'Y'),
  (3,  'SL', 'Sick Leave',       NULL, 'Y'),
  (4,  'RL', 'Recreation Leave', NULL, 'Y'),
  (5,  'EC', 'EL Encashment',    NULL, 'Y'),
  (6,  'ML', 'Maternity Leave',  NULL, 'Y'),
  (12, 'CL', 'Casual Leave',     1,    'Y');

INSERT INTO employees VALUES
  (100, 'IPI-0100', 'Karim',  'Ahmed',   1, '2020-01-01', 1),
  (200, 'IPI-0200', 'Salma',  'Begum',   1, '2022-01-01', 1),
  (300, 'IPI-0300', 'Hasan',  'Ali',     1, '2025-01-01', 1),
  (901, 'IPI-0901', 'Zakir',  'Hossain', 1, '2015-01-01', 1),
  (902, 'IPI-0902', 'Kamal',  'Uddin',   1, '2014-01-01', 1),
  (903, 'IPI-0903', 'Abdul',  'Mannan',  1, '2013-01-01', 1);

INSERT INTO v_emp VALUES
  (100, 'IPI-0100', 'Karim Ahmed',   'Officer',     'Finance', '2020-01-01', 'Head Office'),
  (200, 'IPI-0200', 'Salma Begum',   'Executive',   'QA',      '2022-01-01', 'Factory'),
  (300, 'IPI-0300', 'Hasan Ali',     'Engineer',    'IT',      '2025-01-01', 'Head Office'),
  (901, 'IPI-0901', 'Zakir Hossain', 'Sr. Manager', 'Finance', '2015-01-01', 'Head Office'),
  (902, 'IPI-0902', 'Kamal Uddin',   'DGM',         'Finance', '2014-01-01', 'Head Office'),
  (903, 'IPI-0903', 'Abdul Mannan',  'HRD Officer', 'HRD',     '2013-01-01', 'Head Office');
`);

// Helper: mirror the PL/SQL anchor resolution in page_433_leave_application_report.sql
function runPage433Balance(leaveId) {
    const lr = db.prepare(`SELECT * FROM leave_request WHERE leave_id = ?`).get(leaveId);
    assert.ok(lr, `Leave request ${leaveId} not found`);
    const emp = db.prepare(`SELECT * FROM employees WHERE id = ?`).get(lr.empid);

    let selfCons = db.prepare(`SELECT * FROM leave_consumption WHERE leave_id = ?`).get(leaveId);
    let ltRow = null;
    if (selfCons) {
        ltRow = db.prepare(`SELECT * FROM leave_types WHERE lt_id = ?`).get(selfCons.leave_type_id);
    } else if (/^\d+$/.test(String(lr.leave_type).trim())) {
        ltRow = db.prepare(`SELECT * FROM leave_types WHERE lt_id = ?`).get(Number(lr.leave_type));
    } else {
        ltRow = db
            .prepare(
                `SELECT * FROM leave_types
                  WHERE UPPER(TRIM(short_code)) = UPPER(TRIM(?))
                    AND (com_id = ? OR com_id IS NULL)
                  ORDER BY CASE WHEN com_id = ? THEN 0 ELSE 1 END,
                           CASE WHEN active_flag = 'Y' THEN 0 ELSE 1 END,
                           lt_id
                  LIMIT 1`
            )
            .get(lr.leave_type, emp.com_id, emp.com_id);
    }

    const appShortCode = ltRow ? ltRow.short_code.trim().toUpperCase() : String(lr.leave_type).trim().toUpperCase();
    const appTypeName = ltRow ? ltRow.leave_type_name : appShortCode;
    const appStatus = String(lr.leave_status).trim().toUpperCase();
    const appYear = selfCons && selfCons.consum_year != null ? selfCons.consum_year : Number(lr.l_start_date.slice(0, 4));
    const appDays = appStatus === 'A' && selfCons ? selfCons.consumed_days : lr.proposed_days;

    let selfConsId = selfCons ? selfCons.consumption_id : null;
    let selfConsDate = selfCons ? (selfCons.consumption_date || selfCons.ent_date).slice(0, 10) : null;

    if (selfConsId == null && appStatus === 'A') {
        const legacyRow = db.prepare(legacySelfQuerySql).get({
            l_emp_id: lr.empid,
            l_app_short_code: appShortCode,
            l_app_year: appYear,
            l_app_days: appDays,
            l_app_start_date: lr.l_start_date.slice(0, 10),
            l_app_end_date: lr.l_end_date.slice(0, 10),
        });
        if (legacyRow) {
            selfConsId = legacyRow.consumption_id;
            selfConsDate = legacyRow.cons_date;
        }
    }

    const histDate = db
        .prepare(
            `SELECT MAX(SUBSTR(approval_date, 1, 10)) AS d
               FROM leave_app_history
              WHERE leave_id = ? AND UPPER(TRIM(approval_status)) IN ('APPROVED', 'REJECTED')`
        )
        .get(leaveId)?.d;

    const refCutoffDate = (
        selfConsDate ||
        histDate ||
        lr.upd_date ||
        lr.applied_date ||
        lr.l_start_date
    ).slice(0, 10);
    const appStartYyyymm = Number(lr.l_start_date.slice(0, 7).replace('-', ''));

    const rows = db.prepare(balanceQuerySql).all({
        l_leave_id: leaveId,
        l_emp_id: lr.empid,
        l_app_year: appYear,
        l_app_short_code: appShortCode,
        l_app_type_name: appTypeName,
        l_app_days: appDays,
        l_app_status: appStatus,
        l_app_start_date: lr.l_start_date.slice(0, 10),
        l_app_start_yyyymm: appStartYyyymm,
        l_self_cons_id: selfConsId,
        l_ref_cutoff_date: refCutoffDate,
    });

    const byCode = Object.fromEntries(rows.map((r) => [r.short_code, r]));
    return { rows, byCode };
}

// ============================================================================
// TEST 1: Employee 100 — Multi-type, Multi-year, Previous / Current / After,
//         EL Carry-forward, EC Encashment, Late Deductions, Pending & Rejected
// ============================================================================
db.exec(`
-- 2025 allocations & consumptions (must NOT bleed into 2026 CL/SL, MUST carry forward for EL!)
-- EL 2025: earned 24 + legacy opening adj +6 - legacy leave 4 - native EL 5 - native EC 3 - late EL 1 = 17 carry-forward into 2026
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (100, 2, 10, 2025, '2025-01-01', 1),
  (100, 3, 14, 2025, '2025-01-01', 1),
  (100, 1, 24, 2025, '2025-12-31', 1);

INSERT INTO hr_el_legacy_event (empid, event_year, event_date, event_kind, source_days, adjustment_days, active_flag) VALUES
  (100, 2025, '2025-01-01', 'OPENING',    0, 6, 'Y'),
  (100, 2025, '2025-06-10', 'LEAVE',      4, 0, 'Y'),
  (100, 2025, '2025-07-01', 'LEAVE',      9, 0, 'N'); -- inactive, must be ignored

INSERT INTO leave_consumption (consumption_id, leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, ent_date, consum_year, com_id) VALUES
  (401, NULL, 100, 2, 8, '2025-08-01', '2025-08-01', '2025-08-08', '2025-08-01', 2025, 1),
  (402, NULL, 100, 1, 5, '2025-09-01', '2025-09-01', '2025-09-05', '2025-09-01', 2025, 1),
  (403, NULL, 100, 5, 3, '2025-11-01', '2025-11-01', '2025-11-01', '2025-11-01', 2025, 1);

INSERT INTO leave_for_late (empid, deduct_month, deduct_year, leave_type, deduct_days, status, ent_date) VALUES
  (100, 202510, 2025, 'EL', 1, 'POSTED',    '2025-11-02'),
  (100, 202510, 2025, 'CL', 2, 'POSTED',    '2025-11-02'), -- 2025 CL late, must NOT affect 2026
  (100, 202602, 2026, 'CL', 1, 'POSTED',    '2026-03-01'), -- 2026 Feb CL late -> applies to Mar+ apps, NOT Feb apps!
  (100, 202604, 2026, 'CL', 1, 'POSTED',    '2026-05-01'), -- 2026 Apr CL late -> must NOT affect Feb/Mar/Apr apps!
  (100, 202602, 2026, 'CL', 5, 'CANCELLED', '2026-03-01'); -- cancelled, must be ignored

-- 2026 allocations (CL=10 using company LT_ID 12, SL=14, EL=13 -> total EL entitlement = 17 + 13 = 30, RL=0 non-eligible)
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (100, 12, 10, 2026, '2026-01-01', 1),
  (100, 3,  14, 2026, '2026-01-01', 1),
  (100, 1,  13, 2026, '2026-06-30', 1),
  (100, 4,   0, 2026, '2026-01-01', 1);

-- 2027 allocations (future year — must NEVER affect 2026!)
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (100, 1, 30, 2027, '2027-01-31', 1);

-- 2026 Leave Requests in chronological order:
-- #101: Feb 05 CL (2d) - Approved (posted #501 using global LT_ID 2!)
-- #102: Feb 15 SL (3d) - Approved (posted #502)
-- #103: Mar 01 EL (4d) - Approved (posted #503)
-- #104: Mar 10 CL (2d) - Approved (posted #504)  <-- middle app!
-- #105: Mar 15 CL (5d) - Rejected on Mar 16
-- #106: Mar 20 SL (5d) - Approved (posted #505)  <-- AFTER #104 & #105!
-- #107: Apr 05 CL (3d) - Approved (posted #506)  <-- AFTER #104 & #105!
-- #108: Apr 15 CL (1d) - Forwarded/Pending       <-- Open request!
-- #109: Apr 18 SL (2d) - Pending                 <-- Another open request!
INSERT INTO leave_request (leave_id, empid, leave_type, applied_date, l_start_date, l_end_date, proposed_days, leave_status, request_status, ent_date, upd_date) VALUES
  (101, 100, 'CL', '2026-02-01', '2026-02-05', '2026-02-06', 2, 'A', 'A', '2026-02-01', '2026-02-02'),
  (102, 100, '3',  '2026-02-14', '2026-02-15', '2026-02-17', 3, 'A', 'A', '2026-02-14', '2026-02-14'),
  (103, 100, 'EL', '2026-02-26', '2026-03-01', '2026-03-04', 4, 'A', 'A', '2026-02-26', '2026-02-27'),
  (104, 100, '12', '2026-03-08', '2026-03-10', '2026-03-11', 2, 'A', 'A', '2026-03-08', '2026-03-09'),
  (105, 100, 'CL', '2026-03-14', '2026-03-15', '2026-03-19', 5, 'R', 'F', '2026-03-14', '2026-03-16'),
  (106, 100, 'SL', '2026-03-19', '2026-03-20', '2026-03-24', 5, 'A', 'A', '2026-03-19', '2026-03-19'),
  (107, 100, 'CL', '2026-04-02', '2026-04-05', '2026-04-07', 3, 'A', 'A', '2026-04-02', '2026-04-03'),
  (108, 100, 'CL', '2026-04-12', '2026-04-15', '2026-04-15', 1, 'F', 'F', '2026-04-12', '2026-04-12'),
  (109, 100, 'SL', '2026-04-16', '2026-04-18', '2026-04-19', 2, 'P', 'D', '2026-04-16', '2026-04-16');

INSERT INTO leave_consumption (consumption_id, leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, ent_date, consum_year, com_id) VALUES
  (501, 101, 100, 2,  2, '2026-02-02', '2026-02-05', '2026-02-06', '2026-02-02', 2026, 1),
  (502, 102, 100, 3,  3, '2026-02-14', '2026-02-15', '2026-02-17', '2026-02-14', 2026, 1),
  (503, 103, 100, 1,  4, '2026-02-27', '2026-03-01', '2026-03-04', '2026-02-27', 2026, 1),
  (504, 104, 100, 12, 2, '2026-03-09', '2026-03-10', '2026-03-11', '2026-03-09', 2026, 1),
  (505, 106, 100, 3,  5, '2026-03-19', '2026-03-20', '2026-03-24', '2026-03-19', 2026, 1),
  (506, 107, 100, 12, 3, '2026-04-03', '2026-04-05', '2026-04-07', '2026-04-03', 2026, 1);

INSERT INTO leave_app_history (leave_id, approver_level, approver_id, approval_date, approval_status, comments, com_id) VALUES
  (104, 'RP',           901, '2026-03-08', 'APPROVED',  'Recommended', 1),
  (104, 'HOD',          902, '2026-03-09', 'APPROVED',  'Approved',    1),
  (104, 'PLANT_HEAD',   903, NULL,         'CANCELLED', 'Auto cancel', 1),
  (104, 'LEAVE_RECORD', 903, '2026-03-10', 'RECORDED',  'Recorded',    1),
  (105, 'HOD',          902, '2026-03-16', 'REJECTED',  'Peak work',   1);
`);

// Check #101 (First app in Feb: CL 2d). Must NOT include Feb late (posted Mar 1), must NOT include #102..#109!
// Also RL=0 must be hidden; CL, SL, EL must appear in exact order CL -> SL -> EL.
{
    const { rows, byCode } = runPage433Balance(101);
    assert.deepEqual(rows.map((r) => r.short_code), ['CL', 'SL', 'EL']);
    assert.deepEqual(
        [byCode.CL.entitlement_days, byCode.CL.availed_days, byCode.CL.due_days, byCode.CL.applied_days, byCode.CL.balance_days],
        [10, 0, 10, 2, 8],
        'App #101 CL should not double-count self or include later apps/late deductions'
    );
    assert.deepEqual(
        [byCode.SL.entitlement_days, byCode.SL.availed_days, byCode.SL.due_days, byCode.SL.applied_days, byCode.SL.balance_days],
        [14, 0, 14, 0, 14],
        'App #101 SL should not include later SL apps (#102, #106)'
    );
    assert.deepEqual(
        [byCode.EL.entitlement_days, byCode.EL.availed_days, byCode.EL.due_days, byCode.EL.applied_days, byCode.EL.balance_days],
        [30, 0, 30, 0, 30],
        'App #101 EL should carry forward 17 + 13 = 30 and exclude later EL app (#103)'
    );
}

// Check #104 (Middle app in Mar 10: CL 2d, posted #504 on Mar 09).
// Previous: #101 (CL 2d, #501) + Feb CL late (1d, 202602 < 202603) = CL availed 3!
// Previous SL: #102 (SL 3d, #502), excludes later #106 (SL 5d, #505)!
// Previous EL: #103 (EL 4d, #503)!
// Excludes self (#104/#504), Rejected #105, later #106/#107, Open #108/#109, and Apr CL late (202604)!
{
    const { byCode } = runPage433Balance(104);
    assert.deepEqual(
        [byCode.CL.entitlement_days, byCode.CL.availed_days, byCode.CL.due_days, byCode.CL.applied_days, byCode.CL.balance_days],
        [10, 3, 7, 2, 5],
        'App #104 CL must include #101 (2d) + Feb late (1d), exclude self & later #107 & Apr late'
    );
    assert.deepEqual(
        [byCode.SL.entitlement_days, byCode.SL.availed_days, byCode.SL.due_days, byCode.SL.applied_days, byCode.SL.balance_days],
        [14, 3, 11, 0, 11],
        'App #104 SL must include #102 (3d) and exclude later #106 (5d)'
    );
    assert.deepEqual(
        [byCode.EL.entitlement_days, byCode.EL.availed_days, byCode.EL.due_days, byCode.EL.applied_days, byCode.EL.balance_days],
        [30, 4, 26, 0, 26],
        'App #104 EL must include #103 (4d)'
    );
}

// Check #105 (Rejected CL 5d on Mar 16).
// Cutoff = 2026-03-16 -> includes #101 (2d) + #104 (2d) + Feb late (1d) = 5d CL availed; excludes later #106 (Mar 19), #107 (Apr 03)!
// Balance MUST stay equal to Due (5), NOT Due - Applied (0), because it was Rejected!
{
    const { byCode } = runPage433Balance(105);
    assert.deepEqual(
        [byCode.CL.entitlement_days, byCode.CL.availed_days, byCode.CL.due_days, byCode.CL.applied_days, byCode.CL.balance_days],
        [10, 5, 5, 5, 5],
        'Rejected App #105 should show Applied=5, Balance=Due=5, and exclude later #107'
    );
    assert.deepEqual(
        [byCode.SL.entitlement_days, byCode.SL.availed_days, byCode.SL.due_days, byCode.SL.applied_days, byCode.SL.balance_days],
        [14, 3, 11, 0, 11],
        'Rejected App #105 SL should exclude later #106 (Mar 19)'
    );
}

// Check #108 (Open Forwarded CL 1d).
// Live availed = ALL posted 2026 consumptions + ALL 2026 posted late deductions:
// CL: #101(2) + #104(2) + #107(3) + Feb late(1) + Apr late(1) = 9 -> Due=1, Applied=1, Balance=0!
// SL: #102(3) + #106(5) = 8 (excludes Pending #109!) -> Due=6, Applied=0, Balance=6!
{
    const { byCode } = runPage433Balance(108);
    assert.deepEqual(
        [byCode.CL.entitlement_days, byCode.CL.availed_days, byCode.CL.due_days, byCode.CL.applied_days, byCode.CL.balance_days],
        [10, 9, 1, 1, 0],
        'Open App #108 CL must reflect live available balance before approval'
    );
    assert.deepEqual(
        [byCode.SL.entitlement_days, byCode.SL.availed_days, byCode.SL.due_days, byCode.SL.applied_days, byCode.SL.balance_days],
        [14, 8, 6, 0, 6],
        'Open App #108 SL must exclude other pending app #109'
    );
}

// Check Action Taken query for #104: CANCELLED Plant Head must be excluded; order must be RP -> HOD -> HRD
{
    const acts = db.prepare(actionQuerySql).all({ l_leave_id: 104 });
    assert.deepEqual(
        acts.map((a) => [a.approver_level, a.approval_status, a.approver_name]),
        [
            ['RP', 'APPROVED', 'Zakir Hossain'],
            ['HOD', 'APPROVED', 'Kamal Uddin'],
            ['LEAVE_RECORD', 'RECORDED', 'Abdul Mannan'],
        ],
        'Action Taken must exclude CANCELLED alternatives and preserve RP -> Final -> HRD order'
    );
}

// ============================================================================
// TEST 2: Employee 200 — All 5 allocated leave types (CL, SL, EL, RL, ML) +
//         Legacy Unlinked Approved Request (no double-count!) + Out-of-order approval
// ============================================================================
db.exec(`
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (200, 2, 10,  2026, '2026-01-01', 1),
  (200, 3, 14,  2026, '2026-01-01', 1),
  (200, 1, 20,  2026, '2026-06-30', 1),
  (200, 4, 15,  2026, '2026-06-30', 1),
  (200, 6, 112, 2026, '2026-01-01', 1);

-- #201: Legacy Approved CL (2d, Feb 10) with UNLINKED LEAVE_CONSUMPTION (leave_id IS NULL, cons_id=601)
-- #202: Applied first (LEAVE_ID=202, Mar 01, CL 3d), approved SECOND (cons_id=603)
-- #203: Applied second (LEAVE_ID=203, Mar 20, CL 4d), approved FIRST (cons_id=602)
INSERT INTO leave_request (leave_id, empid, leave_type, applied_date, l_start_date, l_end_date, proposed_days, leave_status, request_status, ent_date, upd_date) VALUES
  (201, 200, 'CL', '2026-02-09', '2026-02-10', '2026-02-11', 2, 'A', 'A', '2026-02-09', '2026-02-10'),
  (202, 200, 'CL', '2026-02-25', '2026-03-01', '2026-03-03', 3, 'A', 'A', '2026-02-25', '2026-03-05'),
  (203, 200, 'CL', '2026-02-26', '2026-03-20', '2026-03-23', 4, 'A', 'A', '2026-02-26', '2026-02-27');

INSERT INTO leave_consumption (consumption_id, leave_id, empid, leave_type_id, consumed_days, consumption_date, start_date, end_date, ent_date, consum_year, com_id) VALUES
  (601, NULL, 200, 2, 2, '2026-02-10', '2026-02-10', '2026-02-11', '2026-02-10', 2026, 1),
  (602, 203,  200, 2, 4, '2026-02-27', '2026-03-20', '2026-03-23', '2026-02-27', 2026, 1),
  (603, 202,  200, 2, 3, '2026-03-05', '2026-03-01', '2026-03-03', '2026-03-05', 2026, 1);
`);

// Legacy unlinked #201 must show ALL 5 allocated leave types and NOT double-count #601 or include #602/#603!
{
    const { rows, byCode } = runPage433Balance(201);
    assert.deepEqual(rows.map((r) => r.short_code), ['CL', 'SL', 'EL', 'RL', 'ML']);
    assert.deepEqual(
        [byCode.CL.entitlement_days, byCode.CL.availed_days, byCode.CL.due_days, byCode.CL.applied_days, byCode.CL.balance_days],
        [10, 0, 10, 2, 8],
        'Legacy unlinked #201 must not double-count its own unlinked consumption row #601'
    );
    assert.equal(byCode.RL.entitlement_days, 15);
    assert.equal(byCode.ML.entitlement_days, 112);
}

// Out-of-order posting: #203 posted at #602 sees only #601 (2d) -> Availed=2, Due=8, Applied=4, Balance=4
{
    const { byCode } = runPage433Balance(203);
    assert.deepEqual(
        [byCode.CL.entitlement_days, byCode.CL.availed_days, byCode.CL.due_days, byCode.CL.applied_days, byCode.CL.balance_days],
        [10, 2, 8, 4, 4],
        'App #203 posted first (#602) must see #601 (2d) and exclude later-posted #603'
    );
}

// Out-of-order posting: #202 posted at #603 sees #601 (2d) + #602 (4d) = 6d -> Due=4, Applied=3, Balance=1
{
    const { byCode } = runPage433Balance(202);
    assert.deepEqual(
        [byCode.CL.entitlement_days, byCode.CL.availed_days, byCode.CL.due_days, byCode.CL.applied_days, byCode.CL.balance_days],
        [10, 6, 4, 3, 1],
        'App #202 posted second (#603) must see #601 (2d) + #602 (4d) = 6d'
    );
}

// ============================================================================
// TEST 3: Employee 300 — Applying for an UNALLOCATED leave type (e.g., LWP)
//         still shows all allocated types PLUS the applied type row
// ============================================================================
db.exec(`
INSERT INTO leave_allocation (empid, leave_type_id, allocated_days, allocation_year, allocated_date, com_id) VALUES
  (300, 2, 10, 2026, '2026-01-01', 1),
  (300, 3, 14, 2026, '2026-01-01', 1);

INSERT INTO leave_request (leave_id, empid, leave_type, applied_date, l_start_date, l_end_date, proposed_days, leave_status, request_status, ent_date) VALUES
  (301, 300, 'LWP', '2026-05-01', '2026-05-05', '2026-05-06', 2, 'F', 'F', '2026-05-01');
`);

{
    const { rows, byCode } = runPage433Balance(301);
    assert.deepEqual(rows.map((r) => r.short_code), ['CL', 'SL', 'LWP']);
    assert.deepEqual(
        [byCode.LWP.entitlement_days, byCode.LWP.availed_days, byCode.LWP.due_days, byCode.LWP.applied_days, byCode.LWP.balance_days],
        [0, 0, 0, 2, -2],
        'Unallocated leave type LWP must still appear with Applied=2'
    );
    assert.equal(byCode.CL.applied_days, 0);
    assert.equal(byCode.SL.applied_days, 0);
}

console.log('PASS: All Page 433 Leave Application Details Report SQL checks passed.');
