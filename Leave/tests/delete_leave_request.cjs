// Offline regression checks for DELETE_LEAVE_REQUEST.sql and TRG_LEAVE_REQUEST_DELETE.sql.
// Uses Node 24 SQLite to validate the extracted history guard query and status matrix.
// Oracle PL/SQL compilation, FOR UPDATE locking, and trigger execution need an Oracle DB.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const procSql = fs.readFileSync(path.join(root, 'DELETE_LEAVE_REQUEST.sql'), 'utf8');
const trigSql = fs.readFileSync(path.join(root, 'TRG_LEAVE_REQUEST_DELETE.sql'), 'utf8');

function extractHistoryGuard(source, bindToken) {
    const match = source.match(
        /SELECT COUNT\(\*\)\s+INTO v_final_approved_cnt\s+FROM HRMS\.leave_app_history[\s\S]*?;/i
    );
    assert.ok(match, 'Expected final-approval history guard query');
    return match[0]
        .replace(/\s+INTO v_final_approved_cnt/i, '')
        .replace(/\bHRMS\./gi, '')
        .replaceAll(bindToken, ':leave_id');
}

const procHistorySql = extractHistoryGuard(procSql, 'p_leave_id');
const trigHistorySql = extractHistoryGuard(trigSql, ':OLD.leave_id');
assert.equal(procHistorySql, trigHistorySql, 'Procedure and trigger history guards must match');

// Ensure both procedure and trigger check the same status rules.
for (const [label, src] of [['procedure', procSql], ['trigger', trigSql]]) {
    assert.match(src, /IF v_status = 'A' OR v_request_status = 'A' THEN/, `${label}: blocks A`);
    assert.match(
        src,
        /IF v_status IS NULL OR v_status NOT IN \('P', 'D', 'F', 'R'\)\s+OR v_request_status IS NULL OR v_request_status NOT IN \('D', 'F'\)/,
        `${label}: allows only P/D/F/R in D/F stages`
    );
    assert.match(src, /DELETE FROM HRMS\.leave_app_history/, `${label}: deletes child history`);
}
assert.match(procSql, /p_actor_id IN NUMBER DEFAULT NULL/, 'Optional ownership parameter');
assert.match(procSql, /FOR UPDATE;/, 'Row lock before validation/delete');

const db = new DatabaseSync(':memory:');
db.exec(`
    PRAGMA foreign_keys = ON;
    CREATE TABLE leave_request (
        leave_id INTEGER PRIMARY KEY,
        empid INTEGER NOT NULL,
        leave_status TEXT,
        request_status TEXT
    );
    CREATE TABLE leave_app_history (
        id INTEGER PRIMARY KEY,
        leave_id INTEGER NOT NULL REFERENCES leave_request(leave_id),
        approver_level TEXT,
        approval_status TEXT
    );
    CREATE TABLE leave_consumption (
        consumption_id INTEGER PRIMARY KEY,
        leave_id INTEGER UNIQUE REFERENCES leave_request(leave_id)
    );
`);

function simulateDelete(leaveId, actorId = null) {
    if (leaveId == null) throw new Error('ORA-20001');
    const row = db.prepare('SELECT empid, leave_status, request_status FROM leave_request WHERE leave_id = ?').get(leaveId);
    if (!row) throw new Error('ORA-20002');
    if (actorId != null && row.empid !== actorId) throw new Error('ORA-20005');

    const status = row.leave_status == null ? null : row.leave_status.trim().toUpperCase();
    const stage = row.request_status == null ? null : row.request_status.trim().toUpperCase();

    if (status === 'A' || stage === 'A') throw new Error('ORA-20003: approved');
    if (!status || !['P', 'D', 'F', 'R'].includes(status) || !stage || !['D', 'F'].includes(stage)) {
        throw new Error('ORA-20003: invalid status');
    }

    const cnt = Object.values(db.prepare(procHistorySql).get({ leave_id: leaveId }))[0];
    if (cnt > 0) throw new Error('ORA-20003: final approval history');

    db.exec('SAVEPOINT delete_leave_request_start');
    try {
        db.prepare('DELETE FROM leave_app_history WHERE leave_id = ?').run(leaveId);
        db.prepare('DELETE FROM leave_request WHERE leave_id = ?').run(leaveId);
        db.exec('RELEASE delete_leave_request_start');
    } catch (err) {
        db.exec('ROLLBACK TO delete_leave_request_start');
        db.exec('RELEASE delete_leave_request_start');
        throw err;
    }
}

function seed(leaveId, empid, status, stage, history = [], hasConsumption = false) {
    db.prepare('INSERT INTO leave_request (leave_id, empid, leave_status, request_status) VALUES (?, ?, ?, ?)')
        .run(leaveId, empid, status, stage);
    let hid = leaveId * 100;
    for (const [level, hStatus] of history) {
        db.prepare('INSERT INTO leave_app_history (id, leave_id, approver_level, approval_status) VALUES (?, ?, ?, ?)')
            .run(++hid, leaveId, level, hStatus);
    }
    if (hasConsumption) {
        db.prepare('INSERT INTO leave_consumption (consumption_id, leave_id) VALUES (?, ?)')
            .run(leaveId, leaveId);
    }
}

// 1. Allowed cases: any request prior to final approval.
seed(1, 10, 'P', 'D');
simulateDelete(1, 10);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 1').get().c, 0);

seed(2, 10, 'D', 'D');
simulateDelete(2); // 1-arg backwards compatibility (actorId omitted)
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 2').get().c, 0);

// Forwarded, waiting on RP
seed(3, 10, 'F', 'F', [
    ['RP', 'PENDING'],
    ['HOD', 'WAITING'],
    ['PLANT_HEAD', 'WAITING'],
    ['LEAVE_RECORD', 'WAITING']
]);
simulateDelete(3, 10);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 3').get().c, 0);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_app_history WHERE leave_id = 3').get().c, 0);

// RP recommended, waiting on HOD / Plant Head final approval -> still deletable!
seed(4, 10, 'F', 'F', [
    ['RP', 'APPROVED'],
    ['HOD', 'PENDING'],
    ['PLANT_HEAD', 'PENDING'],
    ['LEAVE_RECORD', 'WAITING']
]);
simulateDelete(4, 10);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 4').get().c, 0);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_app_history WHERE leave_id = 4').get().c, 0);

// Rejected by RP or final approver -> deletable!
seed(5, 10, 'R', 'F', [
    ['RP', 'APPROVED'],
    ['HOD', 'REJECTED'],
    ['PLANT_HEAD', 'CANCELLED'],
    ['LEAVE_RECORD', 'CANCELLED']
]);
simulateDelete(5, 10);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 5').get().c, 0);

// 2. Blocked cases: final approved or invalid or wrong owner or posted consumption.
// Final approved, awaiting HRD record
seed(6, 10, 'A', 'A', [
    ['RP', 'APPROVED'],
    ['HOD', 'APPROVED'],
    ['PLANT_HEAD', 'CANCELLED'],
    ['LEAVE_RECORD', 'PENDING']
], true);
assert.throws(() => simulateDelete(6, 10), /ORA-20003/);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 6').get().c, 1);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_app_history WHERE leave_id = 6').get().c, 4);

// Final approved and HRD recorded
seed(7, 10, 'A', 'A', [
    ['PLANT_HEAD', 'APPROVED'],
    ['LEAVE_RECORD', 'RECORDED']
], true);
assert.throws(() => simulateDelete(7, 10), /ORA-20003/);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 7').get().c, 1);

// Inconsistent parent F/F but HOD already APPROVED in history -> blocked by history guard
seed(8, 10, 'F', 'F', [
    ['RP', 'APPROVED'],
    ['HOD', 'APPROVED'],
    ['LEAVE_RECORD', 'PENDING']
]);
assert.throws(() => simulateDelete(8, 10), /ORA-20003: final approval history/);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_app_history WHERE leave_id = 8').get().c, 3);

// Inconsistent parent F/F but LEAVE_RECORD already RECORDED -> blocked by history guard
seed(9, 10, 'F', 'F', [
    ['LEAVE_RECORD', 'RECORDED']
]);
assert.throws(() => simulateDelete(9, 10), /ORA-20003: final approval history/);

// Unknown / NULL status -> blocked
seed(10, 10, null, 'D');
assert.throws(() => simulateDelete(10, 10), /ORA-20003: invalid status/);

// Wrong owner when p_actor_id is supplied -> blocked
seed(11, 10, 'F', 'F', [['RP', 'PENDING']]);
assert.throws(() => simulateDelete(11, 99), /ORA-20005/);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 11').get().c, 1);

// Inconsistent parent F/F with linked consumption row -> FK failure rolls back history delete
seed(12, 10, 'F', 'F', [['RP', 'PENDING']], true);
assert.throws(() => simulateDelete(12, 10), /FOREIGN KEY/);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_app_history WHERE leave_id = 12').get().c, 1);
assert.equal(db.prepare('SELECT COUNT(*) AS c FROM leave_request WHERE leave_id = 12').get().c, 1);

console.log('PASS: delete_leave_request and trg_leave_request_delete status matrix, RP-recommended deletion, final-approval blocks, ownership check, and FK rollback.');
