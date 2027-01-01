// Offline checks of the actual package SQL and report query using Node 24 SQLite.
// Oracle compilation, PL/SQL routing, locks and savepoints need the Oracle test script.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const root = path.resolve(__dirname, '..');
const source = fs.readFileSync(path.join(root, 'PKG_LEAVE_APPROVAL.sql'), 'utf8');
const db = new DatabaseSync(':memory:');
db.function('TO_CHAR', value => value == null ? null : String(value));
db.function('TRIM', value => value == null ? null : (String(value).trim() || null));
db.function('FN_LEAVE_TYPE_ID', (value, company, activeOnly) => Number(value)); // Numeric fixture IDs only.
db.exec(`
    CREATE TABLE employees (id INTEGER PRIMARY KEY, f_name TEXT, l_name TEXT, com_id INTEGER DEFAULT 1);
    CREATE TABLE leave_app_history (
        id INTEGER PRIMARY KEY, leave_id INTEGER, approver_level TEXT, approver_id INTEGER,
        approval_status TEXT, com_id INTEGER, approval_date TEXT, comments TEXT, upd_date TEXT, upd_by INTEGER);
    CREATE TABLE leave_request (
        leave_id INTEGER PRIMARY KEY, empid INTEGER, leave_status TEXT, request_status TEXT,
        leave_type TEXT, leave_balance REAL, leave_taken REAL, applied_date TEXT,
        l_start_date TEXT, l_end_date TEXT, proposed_days REAL, leave_purpose TEXT,
        app_leave_typ TEXT, leave_address TEXT, ent_date TEXT, ent_by INTEGER,
        upd_date TEXT, upd_by INTEGER, comments TEXT);
    CREATE TABLE leave_allocation (empid INTEGER, leave_type_id INTEGER, allocation_year INTEGER, allocated_days REAL);
    CREATE TABLE leave_consumption (leave_id INTEGER UNIQUE, empid INTEGER, leave_type_id INTEGER, consum_year INTEGER, consumed_days REAL);
    INSERT INTO employees (id,f_name,l_name) VALUES (10,'Test','Applicant'),
        (101, 'Test', 'RP'), (102, 'Test', 'HOD'),
        (103, 'Test', 'Plant'), (104, 'Test', 'MD'), (105, 'Test', 'HRD');
`);

function oracleQuery(sql) {
    return sql.replace(/\bHRMS\./gi, '')
        .replaceAll("e.f_name || ' ' || e.l_name", "IFNULL(e.f_name, '') || ' ' || IFNULL(e.l_name, '')")
        .replace(/\bNVL\(/gi, 'IFNULL(')
        .replace(/\bLISTAGG\(/gi, 'GROUP_CONCAT(')
        .replace(/\s+WITHIN GROUP \(ORDER BY h\.id\)/gi, '')
        .replace(/EXTRACT\(YEAR FROM lr\.l_start_date\)/gi, "CAST(strftime('%Y',lr.l_start_date) AS INTEGER)")
        .replace(/\bSYSDATE\b/g, 'CURRENT_TIMESTAMP');
}
const balanceViewSQL = fs.readFileSync(path.join(root, 'V_LEAVE_YEAR_BALANCE.sql'), 'utf8').split(/\bAS\s*\r?\n/)[1];
db.exec('CREATE VIEW v_leave_year_balance AS ' + oracleQuery(balanceViewSQL));
function statement(sql) {
    return oracleQuery(sql)
        .replace(/l_step\.approver_level/g, ':role')
        .replace(/l_step\.id/g, ':history_id')
        .replace(/\bp_leave_id\b/g, ':leave_id')
        .replace(/\bp_actor_id\b/g, ':actor_id')
        .replace(/\bp_comments\b/g, ':comments')
        .replace(/\bl_final_comments\b/g, ':comments')
        .replace(/\bl_action\b/g, ':action');
}
function run(sql, values) {
    const compiled = statement(sql);
    const params = Object.fromEntries([...compiled.matchAll(/:(\w+)/g)].map(match => [match[1], values[match[1]]]));
    return db.prepare(compiled).run(params);
}
const updates = [...source.matchAll(/UPDATE leave_app_history\s+SET[\s\S]*?;/g)].map(match => match[0]);
assert.equal(updates.length, 7, 'Review SQL extraction if the package changes');
const [resolveActor, cancelAll, activateFinals, cancelAlternatives, activateHRD] = updates;
const resolveRequest = source.match(/UPDATE leave_request\s+SET leave_status = CASE[\s\S]*?;/)[0];
const aggregate = source.match(/SELECT COUNT\(CASE WHEN approver_level = 'RP'[\s\S]*?FROM leave_app_history WHERE leave_id = p_leave_id;/)[0];
const variables = aggregate.match(/\bINTO ([\s\S]*?)\s+FROM/)[1].split(',').map(name => name.trim());
const aggregateSQL = aggregate.replace(/\s+INTO [\s\S]*?\s+FROM/, ' FROM');
const groupExpressions = [...source.matchAll(/l_valid :=\s+([\s\S]*?);/g)].map(match => match[1]);
assert.equal(groupExpressions.length, 3);
function validGroup(status) {
    const counts = Object.values(db.prepare(statement(aggregateSQL)).get({ leave_id: 1 }));
    const values = Object.fromEntries(variables.map((name, i) => [name, counts[i]]));
    const expression = groupExpressions[{ F: 0, A: 1, R: 2 }[status]]
        .replace(/\bAND\b/g, '&&').replace(/\bOR\b/g, '||')
        .replace(/<>/g, '!==').replace(/(?<![<>!=])=(?!=)/g, '===');
    return new Function(...Object.keys(values), `return (${expression});`)(...Object.values(values));
}
const reportSQL = oracleQuery(fs.readFileSync(path.join(root, 'page_419_leave_request_report.sql'), 'utf8'));
function report() { return db.prepare(reportSQL).get({ USER_ID: 10 }); }
const diagnosticSource = fs.readFileSync(path.join(root, 'CHECK_COMPANY_APPROVAL.sql'), 'utf8');
const groupDiagnosticSQL = diagnosticSource.match(/SELECT lr\.leave_id, COUNT\(h\.id\)[\s\S]*?;/)[0];
function groupIssues() { return db.prepare(oracleQuery(groupDiagnosticSQL)).all(); }
function seed(roles, rp = false) {
    db.exec('DELETE FROM leave_consumption; DELETE FROM leave_app_history; DELETE FROM leave_request;');
    db.exec("INSERT INTO leave_request (leave_id,empid,leave_type,l_start_date,leave_status,request_status) VALUES (1,10,'1','2099-01-01','F','F');");
    const insert = db.prepare('INSERT INTO leave_app_history (id,leave_id,approver_level,approver_id,approval_status,com_id) VALUES (?,1,?,?,?,1)');
    let id = 1;
    if (rp) insert.run(id++, 'RP', 101, 'PENDING');
    for (const [role, person] of roles) insert.run(id++, role, person, rp ? 'WAITING' : 'PENDING');
    insert.run(id, 'LEAVE_RECORD', 105, 'WAITING');
    assert.equal(validGroup('F'), true);
    assert.equal(groupIssues().length, 0, 'Valid alternative candidates are not diagnostic errors');
}
function decide(person, action) {
    const actor = db.prepare("SELECT * FROM leave_app_history WHERE leave_id=1 AND approver_id=? AND approval_status='PENDING'").get(person);
    assert.ok(actor, 'Actor must have a pending assignment');
    const values = { leave_id: 1, actor_id: person, history_id: actor.id,
        action, role: actor.approver_level, comments: 'Offline SQL test' };
    assert.equal(run(resolveActor, values).changes, 1);
    if (action === 'REJECT') run(cancelAll, values);
    else if (action === 'APPROVE' && actor.approver_level === 'RP') run(activateFinals, values);
    else if (action === 'APPROVE') {
        run(cancelAlternatives, values);
        assert.equal(run(activateHRD, values).changes, 1);
    }
    run(resolveRequest, values);
    const request = db.prepare('SELECT leave_status,request_status FROM leave_request WHERE leave_id=1').get();
    assert.equal(validGroup(request.leave_status), true);
    assert.equal(groupIssues().length, 0);
    return request;
}

let cases = 0;
for (const [roles, rp] of [
    [[['HOD', 102]], true],
    [[['HOD', 102]], false],
    [[['HOD', 102], ['PLANT_HEAD', 103]], true],
    [[['HOD', 102], ['PLANT_HEAD', 103]], false],
    [[['PLANT_HEAD', 103], ['MANAGING_DIRECTOR', 104]], false],
    [[['PLANT_HEAD', 103]], true],
    [[['PLANT_HEAD', 103]], false],
    [[['MANAGING_DIRECTOR', 104]], false]
]) {
    for (const [, winner] of roles) {
        seed(roles, rp);
        if (rp) {
            assert.equal(report().leave_status, 'Pending with Test RP (RP)');
            assert.deepEqual({ ...decide(101, 'APPROVE') }, { leave_status: 'F', request_status: 'F' });
        }
        assert.ok(report().leave_status.startsWith('Pending with '));
        assert.equal(report().leave_status.split(', ').length, roles.length);
        for (const removed of ['pending_with', 'pending_role', 'current_stage']) {
            assert.equal(Object.hasOwn(report(), removed), false);
        }
        assert.deepEqual({ ...decide(winner, 'APPROVE') }, { leave_status: 'A', request_status: 'A' });
        assert.equal(report().leave_status, 'Approved', 'HRD recording pending still displays Approved');
        const finals = db.prepare("SELECT * FROM leave_app_history WHERE approver_level IN ('HOD','PLANT_HEAD','MANAGING_DIRECTOR')").all();
        assert.equal(finals.filter(row => row.approval_status === 'APPROVED').length, 1);
        assert.equal(finals.filter(row => row.approval_status === 'CANCELLED').length, roles.length - 1);
        decide(105, 'RECORD');
        assert.equal(report().leave_status, 'Approved');
        seed(roles, rp);
        if (rp) decide(101, 'APPROVE');
        assert.deepEqual({ ...decide(winner, 'REJECT') }, { leave_status: 'R', request_status: 'F' });
        assert.equal(report().leave_status, 'Rejected');
        assert.equal(db.prepare("SELECT COUNT(*) AS n FROM leave_app_history WHERE approval_status IN ('PENDING','WAITING')").get().n, 0);
        cases += 2;
    }
}
seed([['HOD', 102], ['PLANT_HEAD', 103]], true);
decide(101, 'REJECT');
assert.equal(report().leave_status, 'Rejected');

// Invalid group combinations, duplicate assignees, missing routes and user isolation.
seed([['HOD', 102], ['PLANT_HEAD', 103]], true);
db.exec("UPDATE leave_app_history SET approval_status='PENDING' WHERE approver_level='HOD';");
assert.equal(validGroup('F'), false);
assert.ok(report().leave_status.startsWith('Pending with '));
assert.equal(groupIssues().length, 1);
seed([['HOD', 102], ['PLANT_HEAD', 103]], false);
db.exec("UPDATE leave_app_history SET approval_status='WAITING' WHERE approver_level='PLANT_HEAD';");
assert.equal(validGroup('F'), false);
assert.equal(groupIssues().length, 1, 'Sequential pending/waiting final roles require review');
seed([['HOD', 102], ['PLANT_HEAD', 103]], false);
db.exec("UPDATE leave_app_history SET approval_status='APPROVED' WHERE approver_level IN ('HOD','PLANT_HEAD'); UPDATE leave_app_history SET approval_status='PENDING' WHERE approver_level='LEAVE_RECORD';");
assert.equal(validGroup('A'), false);
seed([['HOD', 102], ['PLANT_HEAD', 102]], false);
assert.ok(report().leave_status.startsWith('Pending with '));
seed([['PLANT_HEAD', 999]], false);
assert.equal(report().leave_status, 'Pending with Employee ID 999 (Plant Head)');
db.exec("UPDATE employees SET l_name=NULL WHERE id=103;");
seed([['PLANT_HEAD', 103]], false);
assert.equal(report().leave_status, 'Pending with Test (Plant Head)');
db.exec('DELETE FROM leave_app_history;');
assert.equal(report().leave_status, 'Pending');
db.exec("UPDATE leave_request SET leave_status='P',request_status='D';");
assert.equal(report().leave_status, 'Pending');
db.exec('UPDATE leave_request SET empid=20;');
assert.equal(report(), undefined);

seed([['HOD', 102], ['PLANT_HEAD', 103], ['MANAGING_DIRECTOR', 104]], false);
const viewSQL = fs.readFileSync(path.join(root, 'V_LEAVE_APPROVAL_STEPS.sql'), 'utf8').split(/\bAS\s*\r?\n/)[1];
const finalGroups = db.prepare(oracleQuery(viewSQL)).all().filter(row => row.approver_level !== 'LEAVE_RECORD');
assert.ok(finalGroups.every(row => row.step_no === 20));

// A person may approve at the final tier and then record or reject separately as HRD.
seed([['HOD', 102], ['PLANT_HEAD', 103]], false);
db.exec("UPDATE leave_app_history SET approver_id=103 WHERE approver_level='LEAVE_RECORD';");
decide(103, 'APPROVE');
assert.equal(report().leave_status, 'Approved');
decide(103, 'RECORD');
assert.equal(report().leave_status, 'Approved');

// HRD may also reject after final approval; state becomes R/F with LEAVE_RECORD = REJECTED.
seed([['HOD', 102]], true);
decide(101, 'APPROVE');
decide(102, 'APPROVE');
assert.deepEqual({ ...decide(105, 'REJECT') }, { leave_status: 'R', request_status: 'F' });
assert.equal(report().leave_status, 'Rejected');
assert.equal(db.prepare("SELECT approval_status FROM leave_app_history WHERE approver_level='LEAVE_RECORD'").get().approval_status, 'REJECTED');
assert.equal(db.prepare("SELECT approval_status FROM leave_app_history WHERE approver_level='HOD'").get().approval_status, 'APPROVED');
db.exec('INSERT INTO leave_allocation VALUES (10,1,2099,10); INSERT INTO leave_consumption VALUES (NULL,10,1,2099,2);');
assert.equal(report().leave_balance, 8);
assert.equal(report().leave_taken, 2);
db.exec('INSERT INTO leave_consumption VALUES (1,10,1,2099,3);');
assert.equal(report().leave_balance, 5, 'Page 419 reads live balance rather than stale request fields');
assert.equal(report().leave_taken, 5);

// Verify the new company-aware routing structure and HOD lookup SQL exist in PKG_LEAVE_APPROVAL.sql.
assert.match(source, /ELSIF p_company_id = 3 THEN/, 'COM_ID = 3 plant routing branch exists');
assert.match(source, /FUNCTION is_v_dept_head\b/, 'V_LEAVE_ROLES DEPT_HEAD helper exists');
assert.match(source, /UPPER\(TRIM\(h\.status\)\) IN \('ACTIVE', '1', 'Y'\)/, 'HOD accepts ACTIVE/1/Y');
assert.doesNotMatch(source, /check_local_approver/, 'Cross-company RP/HOD are not rejected by local-only check');

// Verify extracted HOD lookup SQL against SQLite tables (same-company, cross-company, DEPT_HEAD fallback).
db.exec(`
    CREATE TABLE emp_rp (emp_id INTEGER, rep_person_id INTEGER, status TEXT);
    CREATE TABLE hod (dept_id INTEGER, hod_id INTEGER, status TEXT);
    CREATE TABLE v_leave_roles (id INTEGER, company_id INTEGER, role_code TEXT, active_yn TEXT);
    ALTER TABLE employees ADD COLUMN dept_id INTEGER;
    ALTER TABLE employees ADD COLUMN status INTEGER DEFAULT 1;
    INSERT INTO employees (id,f_name,l_name,com_id,dept_id,status) VALUES
        (201,'HO','Emp',1,10,1), (202,'HO','HOD',1,10,1), (203,'HO','RP',1,10,1),
        (204,'Plant','Head',1,99,1), (205,'MD','User',1,99,1), (206,'HRD','User',1,99,1),
        (301,'Factory','Emp',3,20,1), (302,'Factory','HOD',3,20,1), (303,'Factory','RP',3,20,1),
        (304,'Factory','PlantHead',3,99,1),
        (401,'Com2','Emp',2,30,1), (402,'Cross','HOD',1,30,1),
        (501,'Role','Emp',2,40,1), (502,'Role','DeptHead',2,40,1);
    INSERT INTO hod VALUES (10,202,'ACTIVE'), (20,302,'1'), (30,402,'Y');
    INSERT INTO emp_rp VALUES (201,203,'ACTIVE'), (301,303,'1'), (501,502,'Y');
    INSERT INTO v_leave_roles VALUES
        (204,1,'PLANT_HEAD','Y'), (205,1,'MANAGING_DIRECTOR','Y'), (206,1,'LEAVE_RECORD','Y'),
        (205,2,'MANAGING_DIRECTOR','Y'), (206,2,'LEAVE_RECORD','Y'), (502,2,'DEPT_HEAD','Y'),
        (304,3,'PLANT_HEAD','Y'), (205,3,'MANAGING_DIRECTOR','Y'), (206,3,'LEAVE_RECORD','Y');
`);
const sameCoHodSQL = oracleQuery(source.match(/SELECT h\.hod_id INTO l_id FROM hod h[\s\S]*?AND head_emp\.com_id = p_company_id[\s\S]*?;/)[0])
    .replace(/\s+INTO l_id\s+/, ' ').replace(/\bl_dept_id\b/g, ':dept_id').replace(/\bp_company_id\b/g, ':company_id');
const crossCoHodSQL = oracleQuery(source.match(/-- 2\. Cross-company active HOD[\s\S]*?(SELECT h\.hod_id INTO l_id FROM hod h[\s\S]*?;)/)[1])
    .replace(/\s+INTO l_id\s+/, ' ').replace(/\bl_dept_id\b/g, ':dept_id');
const vDeptHeadSQL = oracleQuery(source.match(/SELECT COUNT\(\*\) INTO l_count FROM v_leave_roles v[\s\S]*?;/)[0])
    .replace(/\s+INTO l_count\s+/, ' ').replace(/\bp_empid\b/g, ':empid').replace(/\bp_company_id\b/g, ':company_id');
assert.equal(db.prepare(sameCoHodSQL).get({ dept_id: 10, company_id: 1 }).hod_id, 202, 'Same-company HOD found for COM_ID 1');
assert.equal(db.prepare(sameCoHodSQL).get({ dept_id: 30, company_id: 2 }), undefined, 'No same-company HOD for COM_ID 2 dept 30');
assert.equal(db.prepare(crossCoHodSQL).get({ dept_id: 30 }).hod_id, 402, 'Unique cross-company HOD found for COM_ID 2 dept 30');
assert.equal(Object.values(db.prepare(vDeptHeadSQL).get({ empid: 502, company_id: 2 }))[0], 1, 'V_LEAVE_ROLES DEPT_HEAD fallback recognized');

// Verify extracted role_employee SQL supports global (company_id IS NULL) fallback and company-specific override.
const roleEmpSQL = oracleQuery(source.match(/SELECT r\.id INTO l_id FROM v_leave_roles r[\s\S]*?;/)[0])
    .replace(/\s+INTO l_id\s+/, ' ').replace(/\bp_company_id\b/g, ':company_id').replace(/\bp_role\b/g, ':role');
db.exec(`
    DELETE FROM v_leave_roles;
    INSERT INTO v_leave_roles VALUES
        (206, NULL, 'LEAVE_RECORD', 'Y'),
        (306, 3,    'LEAVE_RECORD', 'Y'),
        (304, 3,    'PLANT_HEAD',   'Y'),
        (205, NULL, 'MANAGING_DIRECTOR', 'Y'),
        (502, NULL, 'DEPT_HEAD', 'Y');
`);
assert.deepEqual(db.prepare(roleEmpSQL).all({ company_id: 1, role: 'LEAVE_RECORD' }).map(r => r.id), [206], 'Global LEAVE_RECORD applies when company has no specific row');
assert.deepEqual(db.prepare(roleEmpSQL).all({ company_id: 2, role: 'LEAVE_RECORD' }).map(r => r.id), [206], 'Global LEAVE_RECORD applies to all companies without override');
assert.deepEqual(db.prepare(roleEmpSQL).all({ company_id: 3, role: 'LEAVE_RECORD' }).map(r => r.id), [306], 'Company-specific LEAVE_RECORD overrides global row for COM_ID 3 only');
assert.deepEqual(db.prepare(roleEmpSQL).all({ company_id: 1, role: 'PLANT_HEAD' }).map(r => r.id), [], 'Company-specific PLANT_HEAD for COM_ID 3 does not leak to COM_ID 1');
assert.deepEqual(db.prepare(roleEmpSQL).all({ company_id: 3, role: 'PLANT_HEAD' }).map(r => r.id), [304], 'Company-specific PLANT_HEAD matches COM_ID 3');
assert.deepEqual(db.prepare(roleEmpSQL).all({ company_id: 1, role: 'MANAGING_DIRECTOR' }).map(r => r.id), [205], 'Global MD applies to COM_ID 1');
assert.equal(Object.values(db.prepare(vDeptHeadSQL).get({ empid: 502, company_id: 1 }))[0], 1, 'Global DEPT_HEAD recognized for any company');
db.exec("INSERT INTO v_leave_roles VALUES (207, NULL, 'LEAVE_RECORD', 'Y');");
assert.equal(db.prepare(roleEmpSQL).all({ company_id: 1, role: 'LEAVE_RECORD' }).length, 2, 'Duplicate global roles surface as TOO_MANY_ROWS');
assert.deepEqual(db.prepare(roleEmpSQL).all({ company_id: 3, role: 'LEAVE_RECORD' }).map(r => r.id), [306], 'Company-specific override still resolves cleanly even if global duplicates exist');

db.close();
console.log(`PASS: ${cases} approval/rejection SQL paths, RP rejection, grouping validation, alternative cancellation, HRD recording, company-aware HOD lookups, Page 419 single-column pending names/roles and Approved display, invalid assignments and user isolation. Oracle PL/SQL execution remains unverified.`);
