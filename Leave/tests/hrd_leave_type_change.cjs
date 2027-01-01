// Offline verification for HRD leave type reclassification during RECORD and post-record correction.
// Executes the actual SQL extracted from RECLASSIFY_LEAVE_CONSUMPTION.sql,
// PKG_LEAVE_APPROVAL.sql, P_422 Update the next.sql, P_422 HRD leave type LOV.sql,
// P_422 HRD leave type default.sql, and V_LEAVE_APPROVAL.sql in SQLite (Node 24).
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');

const root = path.resolve(__dirname, '..');
const read = name => fs.readFileSync(path.join(root, name), 'utf8');

const reclassSrc = read('RECLASSIFY_LEAVE_CONSUMPTION.sql');
const reverseSrc = read('REVERSE_LEAVE_CONSUMPTION.sql');
const pkgSrc = read('PKG_LEAVE_APPROVAL.sql');
const viewSrc = read('V_LEAVE_APPROVAL.sql');
const lovSrc = read('P_422 HRD leave type LOV.sql');
const defSrc = read('P_422 HRD leave type default.sql');
const p422ProcSrc = read('P_422 Update the next.sql');
const fnTypeSrc = read('FN_LEAVE_TYPE_ID.sql');
const balanceViewSrc = read('V_LEAVE_YEAR_BALANCE.sql');

// Structural checks on APEX Page 422 wiring and package contracts
assert.match(p422ProcSrc, /p_leave_type\s*=>\s*CASE WHEN l_action = 'RECORD' THEN :P422_LEAVE_TYPE END/,
    'Page 422 process passes P422_LEAVE_TYPE only on RECORD');
assert.match(p422ProcSrc, /ELSIF apex_application\.g_request = 'HRD_REJECT' THEN[\s\S]*l_action := 'REJECT';/,
    'Page 422 process maps HRD_REJECT button to REJECT action');
assert.match(pkgSrc, /PROCEDURE take_action[\s\S]*p_leave_type VARCHAR2 DEFAULT NULL/,
    'take_action exposes backwards-compatible optional p_leave_type');
assert.match(pkgSrc, /PROCEDURE change_leave_type/,
    'PKG_LEAVE_APPROVAL exposes change_leave_type for HRD corrections');
assert.match(pkgSrc, /PROCEDURE hrd_reject_request/,
    'PKG_LEAVE_APPROVAL exposes hrd_reject_request for HRD rejections');
assert.match(pkgSrc, /ELSIF l_action = 'REJECT' AND l_step\.approver_level = 'LEAVE_RECORD' THEN[\s\S]*HRMS\.reverse_leave_consumption/,
    'take_action calls reverse_leave_consumption when HRD rejects');
assert.match(pkgSrc, /IF l_action <> 'RECORD' AND TRIM\(p_leave_type\) IS NOT NULL THEN/,
    'Non-RECORD actions reject p_leave_type');
assert.match(reclassSrc, /LEAST\(l_old_type, l_new_type\)/,
    'RECLASSIFY_LEAVE_CONSUMPTION locks allocations in ascending LEAVE_TYPE_ID order');
assert.match(reclassSrc, /l_old_short = 'EC' OR l_new_short = 'EC'/,
    'RECLASSIFY_LEAVE_CONSUMPTION blocks EC reclassification');
assert.match(viewSrc, /LEAVE_TYPE_ID[\s\S]*LEAVE_TYPE_CODE[\s\S]*LEAVE_TYPE_NAME/,
    'V_LEAVE_APPROVAL exposes resolved leave type columns');
assert.match(lovSrc, /^SELECT\b/i, 'APEX 21.2 LOV SQL must start directly with SELECT (no leading comments or WITH)');
assert.doesNotMatch(lovSrc.trim(), /;$/, 'APEX 21.2 LOV SQL must not end with a semicolon');
assert.match(defSrc, /^SELECT\b/i, 'APEX 21.2 item Source SQL must start directly with SELECT');
assert.doesNotMatch(defSrc.trim(), /;$/, 'APEX 21.2 item Source SQL must not end with a semicolon');

const db = new DatabaseSync(':memory:');
db.function('TRUNC', value => value == null ? null : typeof value === 'number' ? Math.trunc(value) : String(value).slice(0, 10));
db.function('TO_NUMBER', value => value == null ? null : Number(value));
db.function('TO_CHAR', value => value == null ? null : String(value));
db.function('REGEXP_LIKE', (value, pattern) => value != null && new RegExp(pattern).test(String(value)) ? 1 : 0);
db.function('EXTRACT_YEAR', value => value == null ? null : Number(String(value).slice(0, 4)));

function toSqlite(sql) {
    return sql
        .replace(/\bHRMS\./gi, '')
        .replace(/\bNVL\(/gi, 'IFNULL(')
        .replace(/\s+INTO\s+[\s\S]*?\s+FROM/gi, ' FROM')
        .replace(/\s+FOR UPDATE/gi, '')
        .replace(/\bSYSDATE\b/g, 'CURRENT_TIMESTAMP')
        .replace(/EXTRACT\s*\(\s*YEAR\s+FROM\s+([^)]+)\)/gi, 'EXTRACT_YEAR($1)')
        .replace(/\bl_request\.([a-z_]+)/g, ':request_$1')
        .replace(/(?<!:)\b(p_leave_id|p_company_id|p_actor_id|p_empid|p_type_id|p_year|p_active_only|l_value|l_old_type|l_new_type|l_type|l_year|l_allocated|l_consumed|l_new_allocated|l_new_consumed|l_company|l_app_leave_typ)\b/g, ':$1');
}

function runQuery(sql, values = {}, mode = 'all') {
    const compiled = toSqlite(sql);
    const params = Object.fromEntries([...compiled.matchAll(/:(\w+)/g)].map(m => [m[1], values[m[1]]]));
    return db.prepare(compiled)[mode](params);
}

db.exec(`
    CREATE TABLE employees (id INTEGER PRIMARY KEY, emp_id TEXT, f_name TEXT, l_name TEXT, com_id INTEGER, status INTEGER);
    CREATE TABLE v_emp (emp_id INTEGER PRIMARY KEY, ipi TEXT, fullname TEXT, department TEXT, designation TEXT);
    CREATE TABLE v_leave_roles (company_id INTEGER, role_code TEXT, id INTEGER, active_yn TEXT);
    CREATE TABLE leave_types (
        lt_id INTEGER PRIMARY KEY, short_code TEXT, leave_type_name TEXT,
        com_id INTEGER, active_flag TEXT, is_paid TEXT
    );
    CREATE TABLE leave_request (
        leave_id INTEGER PRIMARY KEY, empid INTEGER, leave_type TEXT,
        leave_balance REAL, leave_taken REAL, l_start_date TEXT, l_end_date TEXT,
        proposed_days REAL, leave_purpose TEXT, leave_status TEXT, request_status TEXT,
        app_leave_typ TEXT, upd_date TEXT, upd_by INTEGER
    );
    CREATE TABLE leave_app_history (
        id INTEGER PRIMARY KEY, leave_id INTEGER, approver_level TEXT, approver_id INTEGER,
        approval_date TEXT, approval_status TEXT, comments TEXT, com_id INTEGER,
        upd_date TEXT, upd_by INTEGER
    );
    CREATE TABLE leave_allocation (
        allocation_id INTEGER PRIMARY KEY, empid INTEGER, leave_type_id INTEGER,
        allocation_year INTEGER, allocated_days REAL,
        UNIQUE(empid, leave_type_id, allocation_year)
    );
    CREATE TABLE leave_consumption (
        consumption_id INTEGER PRIMARY KEY AUTOINCREMENT, leave_id INTEGER UNIQUE,
        empid INTEGER, leave_type_id INTEGER, consumed_days REAL,
        consumption_date TEXT, start_date TEXT, end_date TEXT,
        ent_date TEXT, ent_by INTEGER, upd_date TEXT, upd_by INTEGER,
        com_id INTEGER, consum_year INTEGER
    );

    INSERT INTO employees VALUES
        (10, 'IPI-010', 'Test', 'Applicant', 1, 1),
        (102, 'IPI-102', 'Dept', 'Head', 1, 1),
        (105, 'IPI-105', 'HRD', 'Officer', 1, 1);
    INSERT INTO v_emp VALUES
        (10, 'IPI-010', 'Test Applicant', 'IT', 'Officer'),
        (102, 'IPI-102', 'Dept Head', 'IT', 'Manager'),
        (105, 'IPI-105', 'HRD Officer', 'HRD', 'Executive');
    INSERT INTO v_leave_roles VALUES (1, 'LEAVE_RECORD', 105, 'Y');

    INSERT INTO leave_types VALUES
        (1, 'CL', 'Casual Leave', NULL, 'Y', 'Y'),
        (2, 'CL', 'Casual Leave (HO)', 1, 'Y', 'Y'),
        (3, 'SL', 'Sick Leave', NULL, 'Y', 'Y'),
        (4, 'EL', 'Earned Leave', NULL, 'Y', 'Y'),
        (5, 'RL', 'Recreation Leave', NULL, 'Y', 'Y'),
        (6, 'LWP', 'Leave Without Pay', NULL, 'Y', 'N'),
        (7, 'EC', 'EL Encashment', NULL, 'Y', 'Y'),
        (8, 'OLD', 'Inactive Type', NULL, 'N', 'Y'),
        (9, 'CL', 'Other Company CL', 2, 'Y', 'Y');

    INSERT INTO leave_allocation VALUES
        (1, 10, 2, 2099, 10),
        (2, 10, 3, 2099, 14),
        (3, 10, 4, 2099, 20);
`);

db.exec('CREATE VIEW v_leave_year_balance AS ' + toSqlite(balanceViewSrc.split(/\bAS\s*\r?\n/)[1]));

// Extract SQL from FN_LEAVE_TYPE_ID
const typeQueries = [...fnTypeSrc.matchAll(/SELECT (?:lt_id|lt\.lt_id) INTO l_id[\s\S]*?;/g)].map(m => m[0]);
function resolveType(value, company, activeOnly = 1) {
    const normalized = String(value).trim().toUpperCase();
    const rows = runQuery(typeQueries[/^[0-9]+$/.test(normalized) ? 0 : 1],
        { l_value: normalized, p_company_id: company, p_active_only: activeOnly });
    if (rows.length !== 1) throw new Error(rows.length ? 'Ambiguous type (-20833)' : 'Missing/inactive type (-20832)');
    return rows[0].lt_id;
}

// Extract actual SQL statements from RECLASSIFY_LEAVE_CONSUMPTION.sql
const selects = [...reclassSrc.matchAll(/SELECT [\s\S]*?;/g)].map(m => m[0]);
assert.equal(selects.length, 13, 'Review SQL extraction if RECLASSIFY_LEAVE_CONSUMPTION changes');
const [
    lockAllocSql, loadRequestSql, loadCompanySql, activeActorSql,
    hrdRoleSql, hrdStepSql, loadNewTypeSql, loadOldTypeSql,
    linkedConsSql, manualOldSql, manualNewSql, usedBeforeSql, usedAfterSql
] = selects;
const updateConsSql = reclassSrc.match(/UPDATE leave_consumption[\s\S]*?;/)[0];
const insertConsSql = reclassSrc.match(/INSERT INTO leave_consumption[\s\S]*?;/)[0];
const updateReqSql = reclassSrc.match(/UPDATE leave_request[\s\S]*?;/)[0];
assert.doesNotMatch(updateReqSql, /\bl_new_has_alloc\b/, 'SQL UPDATE must not reference PL/SQL BOOLEAN variable');

function reclassify(leaveId, companyId, actorId, newLeaveType) {
    db.exec('SAVEPOINT reclassify_sp;');
    try {
        const values = { p_leave_id: leaveId, p_company_id: companyId, p_actor_id: actorId };
        const req = runQuery(loadRequestSql, values)[0];
        if (!req) throw new Error('Request not found');
        Object.assign(values, Object.fromEntries(Object.entries(req).map(([k, v]) => ['request_' + k, v])));
        const company = Object.values(runQuery(loadCompanySql, values)[0])[0];
        values.l_company = company;
        if (company !== companyId || req.leave_status !== 'A' || req.request_status !== 'A') {
            throw new Error('-20831: Not approved in company');
        }
        if (Object.values(runQuery(activeActorSql, values)[0])[0] !== 1) throw new Error('-20804: Inactive actor');
        if (Object.values(runQuery(hrdRoleSql, values)[0])[0] !== 1) throw new Error('-20839: Not HRD role');
        if (Object.values(runQuery(hrdStepSql, values)[0])[0] !== 1) throw new Error('-20839: No HRD step');
        if (!newLeaveType || !String(newLeaveType).trim()) throw new Error('-20832: Blank leave type');

        values.l_new_type = resolveType(newLeaveType, company, 1);
        const newTypeRow = runQuery(loadNewTypeSql, values)[0];
        const newShort = Object.values(newTypeRow)[0];
        const newIsPaid = Object.values(newTypeRow)[1];

        values.l_old_type = resolveType(req.leave_type, company, 0);
        const oldShort = Object.values(runQuery(loadOldTypeSql, values)[0])[0];
        const oldCode = oldShort || String(values.l_old_type);
        const newCode = newShort || String(values.l_new_type);

        if (values.l_new_type === values.l_old_type) {
            db.exec('RELEASE SAVEPOINT reclassify_sp;');
            return { changed: 0, oldCode, newCode };
        }
        if (oldShort === 'EC' || newShort === 'EC') throw new Error('-20839: EC blocked');

        values.l_year = Number(req.l_start_date.slice(0, 4));
        const newAllocRows = runQuery(lockAllocSql, { p_empid: req.empid, p_type_id: values.l_new_type, p_year: values.l_year });
        if (newAllocRows.length > 1) throw new Error('-20834: Duplicate allocation');
        const hasAlloc = newAllocRows.length === 1;
        values.l_new_allocated = hasAlloc ? newAllocRows[0].allocated_days : null;
        if (newIsPaid === 'Y' && !hasAlloc) throw new Error('-20834: Missing allocation');

        const linked = Object.values(runQuery(linkedConsSql, values)[0]);
        let hasLinked = false;
        if (linked[0] > 0) {
            if (linked[0] !== 1 || linked[1] !== 1) throw new Error('-20835: Consumption mismatch');
            hasLinked = true;
        } else if (Object.values(runQuery(manualOldSql, values)[0])[0] > 0) {
            throw new Error('-20838: Unlinked manual consumption on old type');
        }

        if (Object.values(runQuery(manualNewSql, values)[0])[0] > 0) {
            throw new Error('-20838: Unlinked manual consumption on target type');
        }

        values.l_new_consumed = Object.values(runQuery(usedBeforeSql, values)[0])[0];
        if (newIsPaid === 'Y' && req.proposed_days > values.l_new_allocated - values.l_new_consumed) {
            throw new Error('-20836: Insufficient balance');
        }

        if (hasLinked) {
            assert.equal(runQuery(updateConsSql, values, 'run').changes, 1);
        } else {
            assert.equal(runQuery(insertConsSql, values, 'run').changes, 1);
        }

        values.l_new_consumed = Object.values(runQuery(usedAfterSql, values)[0])[0];
        const arrowPos = (req.app_leave_typ || '').indexOf(' -> ');
        const origCode = arrowPos > 0 ? req.app_leave_typ.slice(0, arrowPos).trim() : oldCode;
        values.l_app_leave_typ = `${origCode} -> ${newCode}`.slice(0, 30);
        runQuery(updateReqSql, values, 'run');

        db.exec('RELEASE SAVEPOINT reclassify_sp;');
        return { changed: 1, oldCode, newCode };
    } catch (err) {
        db.exec('ROLLBACK TO SAVEPOINT reclassify_sp; RELEASE SAVEPOINT reclassify_sp;');
        throw err;
    }
}

function getBal(typeId) {
    return db.prepare('SELECT allocated_days, consumed_days, balance_days FROM v_leave_year_balance WHERE empid=10 AND leave_type_id=? AND leave_year=2099').get(typeId);
}

// Seed an approved 4-day CL request with linked consumption and pending HRD step
db.exec(`
    INSERT INTO leave_request (leave_id, empid, leave_type, leave_balance, leave_taken,
        l_start_date, l_end_date, proposed_days, leave_purpose, leave_status, request_status)
    VALUES (501, 10, '2', 6, 4, '2099-05-01', '2099-05-04', 4, 'Family trip', 'A', 'A');
    INSERT INTO leave_app_history (id, leave_id, approver_level, approver_id, approval_status, com_id)
    VALUES (1, 501, 'HOD', 102, 'APPROVED', 1), (2, 501, 'LEAVE_RECORD', 105, 'PENDING', 1);
    INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, start_date, end_date, ent_by, com_id, consum_year)
    VALUES (501, 10, 2, 4, '2099-05-01', '2099-05-04', 102, 1, 2099);
`);

// 1. Test Page 422 LOV query & default query (adapt KEEP DENSE_RANK for SQLite compatibility)
const sqliteLov = toSqlite(lovSrc.replace(/\(SELECT MAX\(lt2\.lt_id\) KEEP[\s\S]*?OR lt2\.com_id IS NULL\)\)/g, 'NULL'));
const lovRows = db.prepare(sqliteLov).all({ P422_LEAVE_ID: 501, G_COM_ID: 1 });
assert.ok(lovRows.length >= 5, 'LOV returns active company/global leave types');
assert.ok(!lovRows.some(r => r.display_value.startsWith('EC -')), 'LOV excludes EC');
assert.ok(!lovRows.some(r => r.display_value.startsWith('OLD -')), 'LOV excludes inactive types');
assert.equal(lovRows.filter(r => r.display_value.startsWith('CL -')).length, 1, 'LOV prefers company-specific CL over global CL');
assert.match(lovRows.find(r => r.return_value === '2').display_value, /\(Current \| Bal: 6(\.0)? \/ Alloc: 10(\.0)?\)/);
assert.match(lovRows.find(r => r.return_value === '4').display_value, /\(Avail: 20(\.0)? \/ Alloc: 20(\.0)?\)/);
assert.match(lovRows.find(r => r.return_value === '5').display_value, /\(No Allocation\)/);
assert.match(lovRows.find(r => r.return_value === '6').display_value, /\(Unpaid\)/);

const sqliteDef = toSqlite(defSrc.replace(/\(SELECT MAX\(lt2\.lt_id\) KEEP[\s\S]*?OR lt2\.com_id IS NULL\)\)/g, 'NULL'));
assert.equal(db.prepare(sqliteDef).get({ P422_LEAVE_ID: 501, G_COM_ID: 1 }).current_leave_type_id, '2');

// 2. Same-type selection (short code 'CL' resolves to LT_ID 2 = current) is a safe no-op
assert.deepEqual(reclassify(501, 1, 105, 'CL'), { changed: 0, oldCode: 'CL', newCode: 'CL' });
assert.equal(db.prepare('SELECT app_leave_typ FROM leave_request WHERE leave_id=501').get().app_leave_typ, null);

// 3. Unauthorized actor (HOD 102) blocked
assert.throws(() => reclassify(501, 1, 102, 'EL'), /-20839/);

// 4. Blocked target types: EC, inactive, other company, missing allocation (RL)
assert.throws(() => reclassify(501, 1, 105, 'EC'), /-20839/);
assert.throws(() => reclassify(501, 1, 105, '8'), /-20832/);
assert.throws(() => reclassify(501, 1, 105, '9'), /-20832/);
assert.throws(() => reclassify(501, 1, 105, '5'), /-20834/);

// 5. Insufficient target balance rolls back completely
db.exec('INSERT INTO leave_consumption (empid, leave_type_id, consumed_days, start_date, end_date, com_id, consum_year) VALUES (10, 4, 18, \'2099-01-10\', \'2099-01-27\', 1, 2099);');
assert.throws(() => reclassify(501, 1, 105, '4'), /-20836/);
assert.equal(getBal(2).balance_days, 6, 'Failed reclassification leaves CL balance untouched');
assert.equal(getBal(4).balance_days, 2, 'Failed reclassification leaves EL balance untouched');
db.exec('DELETE FROM leave_consumption WHERE leave_id IS NULL AND leave_type_id = 4;');

// 6. Paid -> Paid reclassification (CL -> EL) restores CL and deducts EL atomically
assert.deepEqual(reclassify(501, 1, 105, '4'), { changed: 1, oldCode: 'CL', newCode: 'EL' });
assert.equal(getBal(2).balance_days, 10, 'CL balance fully restored to 10');
assert.equal(getBal(2).consumed_days, 0, 'CL consumed drops to 0');
assert.equal(getBal(4).balance_days, 16, 'EL balance reduced to 16');
assert.equal(getBal(4).consumed_days, 4, 'EL consumed increased to 4');
let req501 = db.prepare('SELECT leave_type, app_leave_typ, leave_balance, leave_taken, upd_by FROM leave_request WHERE leave_id=501').get();
assert.deepEqual({ ...req501 }, { leave_type: '4', app_leave_typ: 'CL -> EL', leave_balance: 16, leave_taken: 4, upd_by: 105 });
let cons501 = db.prepare('SELECT leave_type_id, consumed_days, ent_by, upd_by FROM leave_consumption WHERE leave_id=501').get();
assert.deepEqual({ ...cons501 }, { leave_type_id: 4, consumed_days: 4, ent_by: 102, upd_by: 105 });

// 7. Second reclassification (EL -> LWP unpaid, no allocation!) preserves original applied code 'CL -> LWP'
assert.deepEqual(reclassify(501, 1, 105, '6'), { changed: 1, oldCode: 'EL', newCode: 'LWP' });
assert.equal(getBal(4).balance_days, 20, 'EL balance fully restored to 20');
req501 = db.prepare('SELECT leave_type, app_leave_typ, leave_balance, leave_taken FROM leave_request WHERE leave_id=501').get();
assert.deepEqual({ ...req501 }, { leave_type: '6', app_leave_typ: 'CL -> LWP', leave_balance: 0, leave_taken: 4 });
cons501 = db.prepare('SELECT leave_type_id, consumed_days FROM leave_consumption WHERE leave_id=501').get();
assert.deepEqual({ ...cons501 }, { leave_type_id: 6, consumed_days: 4 });

// 8. Unpaid -> Paid reclassification (LWP -> SL) enforces SL allocation/balance and updates cleanly
assert.deepEqual(reclassify(501, 1, 105, 'SL'), { changed: 1, oldCode: 'LWP', newCode: 'SL' });
assert.equal(getBal(3).balance_days, 10, 'SL balance deducted to 10');
req501 = db.prepare('SELECT leave_type, app_leave_typ, leave_balance, leave_taken FROM leave_request WHERE leave_id=501').get();
assert.deepEqual({ ...req501 }, { leave_type: '3', app_leave_typ: 'CL -> SL', leave_balance: 10, leave_taken: 4 });

// 9. Legacy approved request with unlinked manual consumption on old type is safely blocked (-20838)
db.exec(`
    INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status, request_status)
    VALUES (502, 10, '2', '2099-07-01', '2099-07-02', 2, 'A', 'A');
    INSERT INTO leave_app_history (id, leave_id, approver_level, approver_id, approval_status, com_id)
    VALUES (3, 502, 'HOD', 102, 'APPROVED', 1), (4, 502, 'LEAVE_RECORD', 105, 'PENDING', 1);
    INSERT INTO leave_consumption (empid, leave_type_id, consumed_days, start_date, end_date, com_id, consum_year)
    VALUES (10, 2, 2, '2099-07-01', '2099-07-02', 1, 2099);
`);
assert.throws(() => reclassify(502, 1, 105, '4'), /-20838/);

// 10. Legacy approved request with NO consumption at all inserts linked consumption under target type
db.exec('DELETE FROM leave_consumption WHERE leave_id IS NULL;');
assert.deepEqual(reclassify(502, 1, 105, '4'), { changed: 1, oldCode: 'CL', newCode: 'EL' });
assert.equal(getBal(4).balance_days, 18, 'Legacy unposted request now debited under target EL');
assert.equal(db.prepare('SELECT leave_type_id FROM leave_consumption WHERE leave_id=502').get().leave_type_id, 4);

// 11. REVERSE_LEAVE_CONSUMPTION tests (HRD rejects ANY leave type: paid SL, unpaid LWP, EC, legacy)
const revSelects = [...reverseSrc.matchAll(/SELECT [\s\S]*?;/g)].map(m => m[0]);
assert.equal(revSelects.length, 9, 'Review SQL extraction if REVERSE_LEAVE_CONSUMPTION changes');
const [
    revReqSql, revComSql, revActorSql, revRoleSql, revStepSql,
    revLinkedSql, revManualSql, revAllocSql, revUsedSql
] = revSelects;
const revDeleteSql = reverseSrc.match(/DELETE FROM leave_consumption[\s\S]*?;/)[0];
const revUpdateReqSql = reverseSrc.match(/UPDATE leave_request[\s\S]*?;/)[0];
assert.doesNotMatch(revUpdateReqSql, /\bl_has_linked\b/, 'SQL UPDATE must not reference PL/SQL BOOLEAN variable');

function reverseConsumption(leaveId, companyId, actorId) {
    db.exec('SAVEPOINT rev_sp;');
    try {
        const values = { p_leave_id: leaveId, p_company_id: companyId, p_actor_id: actorId };
        const req = runQuery(revReqSql, values)[0];
        if (!req) throw new Error('Request not found');
        Object.assign(values, Object.fromEntries(Object.entries(req).map(([k, v]) => ['request_' + k, v])));
        const company = Object.values(runQuery(revComSql, values)[0])[0];
        if (company !== companyId) throw new Error('-20805: Company mismatch');
        if (req.leave_status !== 'A' || req.request_status !== 'A') throw new Error('-20831: Not approved');
        if (Object.values(runQuery(revActorSql, values)[0])[0] !== 1) throw new Error('-20804: Inactive actor');
        if (Object.values(runQuery(revRoleSql, values)[0])[0] !== 1) throw new Error('-20839: Not HRD role');
        if (Object.values(runQuery(revStepSql, values)[0])[0] !== 1) throw new Error('-20839: No HRD step');

        const linkedRows = runQuery(revLinkedSql, values);
        const hasLinked = linkedRows.length === 1;
        if (linkedRows.length > 1) throw new Error('-20835: Duplicate linked consumption');
        if (hasLinked) {
            const c = linkedRows[0];
            if (c.empid !== req.empid || c.com_id !== companyId) throw new Error('-20835: Consumption mismatch');
            values.l_type = c.leave_type_id;
            values.l_year = c.consum_year;
        } else {
            values.l_year = Number(req.l_start_date.slice(0, 4));
            try { values.l_type = resolveType(req.leave_type, company, 0); } catch { values.l_type = null; }
            if (values.l_type != null && Object.values(runQuery(revManualSql, values)[0])[0] > 0) {
                throw new Error('-20838: Unlinked manual consumption exists');
            }
        }
        values.l_allocated = null;
        if (values.l_type != null && values.l_year != null) {
            const allocRows = runQuery(revAllocSql, values);
            if (allocRows.length > 1) throw new Error('-20834: Duplicate allocation');
            if (allocRows.length === 1) values.l_allocated = allocRows[0].allocated_days;
        }
        if (hasLinked) {
            assert.equal(runQuery(revDeleteSql, values, 'run').changes, 1);
        }
        if (values.l_type != null && values.l_year != null) {
            values.l_consumed = Object.values(runQuery(revUsedSql, values)[0])[0];
            runQuery(revUpdateReqSql, values, 'run');
        }
        db.exec('RELEASE SAVEPOINT rev_sp;');
    } catch (err) {
        db.exec('ROLLBACK TO SAVEPOINT rev_sp; RELEASE SAVEPOINT rev_sp;');
        throw err;
    }
}

// 11a. Unauthorized actor (HOD 102) cannot reverse consumption
assert.throws(() => reverseConsumption(501, 1, 102), /-20839/);

// 11b. HRD rejects paid SL leave 501 -> linked consumption deleted & SL balance fully restored to 14
reverseConsumption(501, 1, 105);
assert.equal(db.prepare('SELECT COUNT(*) AS n FROM leave_consumption WHERE leave_id=501').get().n, 0);
assert.equal(getBal(3).balance_days, 14, 'SL balance restored to 14 after HRD rejection');
assert.equal(db.prepare('SELECT leave_balance, leave_taken FROM leave_request WHERE leave_id=501').get().leave_balance, 14);

// 11c. HRD rejects unpaid LWP leave (no allocation row) cleanly
db.exec(`
    INSERT INTO leave_request (leave_id, empid, leave_type, leave_balance, leave_taken,
        l_start_date, l_end_date, proposed_days, leave_purpose, leave_status, request_status)
    VALUES (503, 10, '6', 0, 3, '2099-08-01', '2099-08-03', 3, 'Unpaid', 'A', 'A');
    INSERT INTO leave_app_history (id, leave_id, approver_level, approver_id, approval_status, com_id)
    VALUES (5, 503, 'HOD', 102, 'APPROVED', 1), (6, 503, 'LEAVE_RECORD', 105, 'PENDING', 1);
    INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, start_date, end_date, ent_by, com_id, consum_year)
    VALUES (503, 10, 6, 3, '2099-08-01', '2099-08-03', 102, 1, 2099);
`);
reverseConsumption(503, 1, 105);
assert.equal(db.prepare('SELECT COUNT(*) AS n FROM leave_consumption WHERE leave_id=503').get().n, 0);
assert.equal(db.prepare('SELECT leave_balance, leave_taken FROM leave_request WHERE leave_id=503').get().leave_taken, 0);

// 11d. HRD rejects EC leave type too (any leave type is rejectable by HRD)
db.exec(`
    INSERT INTO leave_request (leave_id, empid, leave_type, leave_balance, leave_taken,
        l_start_date, l_end_date, proposed_days, leave_purpose, leave_status, request_status)
    VALUES (504, 10, '7', 0, 5, '2099-09-01', '2099-09-01', 5, 'Encashment', 'A', 'A');
    INSERT INTO leave_app_history (id, leave_id, approver_level, approver_id, approval_status, com_id)
    VALUES (7, 504, 'HOD', 102, 'APPROVED', 1), (8, 504, 'LEAVE_RECORD', 105, 'RECORDED', 1);
    INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, start_date, end_date, ent_by, com_id, consum_year)
    VALUES (504, 10, 7, 5, '2099-09-01', '2099-09-01', 102, 1, 2099);
`);
reverseConsumption(504, 1, 105);
assert.equal(db.prepare('SELECT COUNT(*) AS n FROM leave_consumption WHERE leave_id=504').get().n, 0);

// 11e. Legacy approved leave with unlinked manual consumption is safely blocked (-20838)
db.exec(`
    INSERT INTO leave_request (leave_id, empid, leave_type, l_start_date, l_end_date, proposed_days, leave_status, request_status)
    VALUES (505, 10, '2', '2099-10-01', '2099-10-02', 2, 'A', 'A');
    INSERT INTO leave_app_history (id, leave_id, approver_level, approver_id, approval_status, com_id)
    VALUES (9, 505, 'HOD', 102, 'APPROVED', 1), (10, 505, 'LEAVE_RECORD', 105, 'PENDING', 1);
    INSERT INTO leave_consumption (empid, leave_type_id, consumed_days, start_date, end_date, com_id, consum_year)
    VALUES (10, 2, 2, '2099-10-01', '2099-10-02', 1, 2099);
`);
assert.throws(() => reverseConsumption(505, 1, 105), /-20838/);

// 12. Global LEAVE_RECORD (company_id IS NULL) works when no company-specific role exists,
//     and is overridden when a company-specific LEAVE_RECORD is assigned.
db.exec(`
    DELETE FROM v_leave_roles;
    INSERT INTO employees VALUES (106, 'IPI-106', 'Global', 'HRD', 2, 1);
    INSERT INTO v_leave_roles VALUES (NULL, 'LEAVE_RECORD', 106, 'Y');
    INSERT INTO leave_request (leave_id, empid, leave_type, leave_balance, leave_taken,
        l_start_date, l_end_date, proposed_days, leave_purpose, leave_status, request_status)
    VALUES (506, 10, '2', 8, 2, '2099-11-01', '2099-11-02', 2, 'Global HRD test', 'A', 'A');
    INSERT INTO leave_app_history (id, leave_id, approver_level, approver_id, approval_status, com_id)
    VALUES (11, 506, 'HOD', 102, 'APPROVED', 1), (12, 506, 'LEAVE_RECORD', 106, 'PENDING', 1);
    INSERT INTO leave_consumption (leave_id, empid, leave_type_id, consumed_days, start_date, end_date, ent_by, com_id, consum_year)
    VALUES (506, 10, 2, 2, '2099-11-01', '2099-11-02', 102, 1, 2099);
`);
assert.deepEqual(reclassify(506, 1, 106, '6'), { changed: 1, oldCode: 'CL', newCode: 'LWP' }, 'Global HRD can reclassify for company without specific override');
// Adding a company-specific LEAVE_RECORD for COM_ID 1 blocks the global HRD for COM_ID 1
db.exec("INSERT INTO v_leave_roles VALUES (1, 'LEAVE_RECORD', 105, 'Y');");
assert.throws(() => reclassify(506, 1, 106, '2'), /-20839/, 'Company-specific LEAVE_RECORD overrides global HRD in RECLASSIFY');
assert.throws(() => reverseConsumption(506, 1, 106), /-20839/, 'Company-specific LEAVE_RECORD overrides global HRD in REVERSE');
// Removing the company-specific override restores global HRD access for REVERSE
db.exec("DELETE FROM v_leave_roles WHERE company_id = 1;");
reverseConsumption(506, 1, 106);
assert.equal(db.prepare('SELECT COUNT(*) AS n FROM leave_consumption WHERE leave_id=506').get().n, 0, 'Global HRD can reverse consumption when no company-specific override exists');

db.close();
console.log('PASS: HRD leave type reclassification & HRD rejection (LOV with live balance, default lookup, paid->paid, paid->unpaid LWP, unpaid->paid, HRD reject reversing paid/unpaid/EC consumption and restoring balances, rollback, EC/unauthorized/manual-duplicate blocks, audit preservation). Oracle PL/SQL execution remains unverified.');
