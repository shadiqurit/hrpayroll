// Offline verification for Oracle APEX Page 446 - Employee Wise Manual Attendance Report
// Tests the ACTUAL SQL query extracted from page_446_manual_attendance_report.sql
// using Node 24's built-in node:sqlite.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const reportSql = fs.readFileSync(path.join(root, 'page_446_manual_attendance_report.sql'), 'utf8');

// 1. Static guards: exact Page 446 items, logo preserved, APEX size limit & print safety
assert.ok(
    reportSql.length <= 28500,
    `Page 446 PL/SQL source is ${reportSql.length} chars; must stay well under APEX 32,767-char limit`
);
assert.ok(reportSql.includes(':P446_EMLOYEE'), 'Must bind existing :P446_EMLOYEE');
assert.ok(reportSql.includes(':P446_FDATE'), 'Must bind existing :P446_FDATE');
assert.ok(reportSql.includes(':P446_TDATE'), 'Must bind existing :P446_TDATE');
assert.ok(
    reportSql.includes('http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png'),
    'Must preserve existing logo icon URL'
);
assert.ok(
    reportSql.includes('Employee Wise Manual Attendance'),
    'Must preserve existing subtitle'
);
assert.ok(
    !reportSql.includes('#divToPrint '),
    'CSS must target inner class (.p446), never #divToPrint, so innerHTML printing keeps borders/styles'
);
assert.ok(
    reportSql.includes('@page') && reportSql.includes('portrait'),
    'Print stylesheet must specify A4 portrait'
);
assert.ok(
    reportSql.includes('EmployeeCode:') &&
        reportSql.includes('Employee Name:') &&
        reportSql.includes('Designation:') &&
        reportSql.includes('Department:'),
    'Employee header box must include EmployeeCode, Employee Name, Designation, and Department labels'
);
assert.ok(
    reportSql.includes('Total number of days (Manual Attendance):') &&
        !reportSql.includes('Total number of days (Manual Attendance):&nbsp; 1<'),
    'Footer must display dynamic day count, never hardcoded 1'
);

// 2. Setup SQLite with Oracle-compatible scalar functions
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
db.function('LPAD', (val, len, pad) => (val == null ? null : String(val).padStart(Number(len), String(pad))));
db.function('MOD', (a, b) => (a == null || b == null ? null : Number(a) % Number(b)));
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
        .replace(/\bma\.m_outtime\s*-\s*ma\.m_intime\b/g, 'ORACLE_DATE_DIFF_DAYS(ma.m_outtime, ma.m_intime)')
        .replace(/(?<!:)\b(l_emp_id|l_com_id|l_from_date|l_to_date)\b/g, ':$1');
}

function extractMainQuery(src) {
    const startMarker = 'WITH manual_rows AS (';
    const i1 = src.indexOf(startMarker);
    assert.notEqual(i1, -1, 'Could not find start of main report SQL');
    const tail = src.slice(i1);
    const m = tail.match(/\r?\n[ \t]*\) LOOP\r?\n[ \t]*l_row_count/);
    assert.ok(m, 'Could not find end of main report SQL');
    return toSqlite(tail.slice(0, m.index));
}

const mainQuerySql = extractMainQuery(reportSql);

// 3. Create table & seed data
db.exec(`
CREATE TABLE manual_att (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    empid INTEGER,
    empcode TEXT,
    reason TEXT NOT NULL,
    m_intime TEXT,
    m_outtime TEXT,
    status TEXT DEFAULT 'D',
    comments TEXT,
    com_id INTEGER,
    att_date TEXT
);
`);

const insMa = db.prepare(`
    INSERT INTO manual_att (empid, empcode, reason, m_intime, m_outtime, status, comments, com_id, att_date)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
`);

// Exact 16 rows from the user's screenshot for IPI-001024
const screenshotRows = [
    ['2025-02-08', '2025-02-08 08:00:00', '2025-02-08 21:00:00', 'out of area parking'],
    ['2025-02-09', '2025-02-09 07:00:00', '2025-02-09 21:00:00', 'out of area parking'],
    ['2025-02-10', '2025-02-10 07:00:00', '2025-02-10 19:30:00', 'out of area parking'],
    ['2025-02-19', '2025-02-19 06:00:00', '2025-02-19 17:30:00', 'out of area parking'],
    ['2025-03-20', '2025-03-20 08:00:00', '2025-03-20 23:30:00', 'out of area parking'],
    ['2025-03-22', '2025-03-22 10:00:00', '2025-03-22 16:17:00', 'out of area parking'],
    ['2025-03-23', '2025-03-23 07:55:00', '2025-03-23 17:30:00', 'out of area parking'],
    ['2025-03-25', '2025-03-25 08:00:00', null,                  'out of area parking'],
    ['2025-05-02', '2025-05-02 07:00:00', null,                  'Forget to Punch'],
    ['2025-05-05', '2025-05-05 07:00:00', '2025-05-05 19:00:00', 'Forget to Punch'],
    ['2025-05-27', '2025-05-27 19:00:00', null,                  'Forget to Punch'],
    ['2025-07-19', '2025-07-19 01:00:00', '2025-07-19 22:00:00', 'IT head duty'],
    ['2025-07-29', '2025-07-29 06:00:00', null,                  'Out of Parking'],
    ['2025-08-25', '2025-08-25 06:00:00', null,                  'Out of Parking'],
    ['2025-09-09', '2025-09-09 05:30:00', '2025-09-09 21:00:00', 'Out of Parking'],
    ['2025-09-10', '2025-09-10 05:30:00', '2025-09-10 21:30:00', 'Out of Parking'],
];
for (const [dt, tin, tout, reason] of screenshotRows) {
    insMa.run(1024, 'IPI-001024', reason, tin, tout, 'A', null, 1, dt);
}
// Non-approved rows (must be excluded)
insMa.run(1024, 'IPI-001024', 'Draft',    '2025-09-11 08:00:00', null, 'D', null, 1, '2025-09-11');
insMa.run(1024, 'IPI-001024', 'Pending',  '2025-09-12 08:00:00', null, 'F', null, 1, '2025-09-12');
insMa.run(1024, 'IPI-001024', 'Rejected', '2025-09-13 08:00:00', null, 'R', null, 1, '2025-09-13');

// Overnight + OUT-only + legacy NULL att_date/com_id APPROVED for employee 2001
insMa.run(2001, 'IPI-002001', 'Night shift',     '2025-09-01 22:00:00', '2025-09-02 06:00:00', 'A', null, 1, '2025-09-01');
insMa.run(2001, 'IPI-002001', 'Forgot out',      null,                  '2025-09-02 17:30:00', 'A', null, 1, '2025-09-02');
insMa.run(2001, 'IPI-002001', 'Legacy approved', '2025-09-03 09:00:00', '2025-09-03 18:00:00', 'APPROVED', null, null, null);

const stmt = db.prepare(mainQuerySql);

// Test A: Full 16-row screenshot dataset for 1024
const all1024 = stmt.all({ l_emp_id: 1024, l_com_id: 1, l_from_date: null, l_to_date: null });
assert.equal(all1024.length, 16);
assert.equal(all1024[0].adate, '08 Feb 2025');
assert.equal(all1024[0].aday, 'Saturday');
assert.equal(all1024[0].starttime, '08:00 AM');
assert.equal(all1024[0].endtime, '09:00 PM');
assert.equal(all1024[0].hours_disp, '13:00');
assert.equal(all1024[5].hours_disp, '06:17');
assert.equal(all1024[7].endtime, null);
assert.equal(all1024[7].hours_disp, null);
assert.equal(all1024[15].adate, '10 Sep 2025');
assert.equal(all1024[15].hours_disp, '16:00');

// Test B: Date Range filter (:P446_FDATE .. :P446_TDATE)
const mar1024 = stmt.all({ l_emp_id: 1024, l_com_id: 1, l_from_date: '2025-03-01', l_to_date: '2025-03-31' });
assert.equal(mar1024.length, 4);
assert.equal(mar1024[0].adate, '20 Mar 2025');
assert.equal(mar1024[3].adate, '25 Mar 2025');

// Test C: Overnight, OUT-only, and legacy NULL att_date/com_id APPROVED for 2001
const sep2001 = stmt.all({ l_emp_id: 2001, l_com_id: 1, l_from_date: '2025-09-01', l_to_date: '2025-09-30' });
assert.equal(sep2001.length, 3);
assert.equal(sep2001[0].hours_disp, '08:00');
assert.equal(sep2001[1].starttime, null);
assert.equal(sep2001[1].endtime, '05:30 PM');
assert.equal(sep2001[1].hours_disp, null);
assert.equal(sep2001[2].adate, '03 Sep 2025');
assert.equal(sep2001[2].hours_disp, '09:00');

console.log(`PASS: Page 446 Manual Attendance Report verified (${reportSql.length} chars, logo & layout preserved, :P446_EMLOYEE / :P446_FDATE / :P446_TDATE).`);
