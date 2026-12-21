-- ============================================================================
-- Report Calling Dashboard & Permission System
-- File: 98_test_report_permissions.sql
-- Purpose:
--   Self-contained, rollback-safe PL/SQL test suite validating:
--     1. Super Admin (USER_GRP = 1) automatic full access
--     2. Default user (USER_GRP = 0) denied by default (dashboard + reports)
--     3. User Group permission grant + automatic dashboard visibility
--     4. Employee DENY override beats Group permission
--     5. Employee ALLOW override grants extra report & dashboard access
--     6. Expired Employee override is automatically ignored
--     7. Explicit Dashboard DENY blocks dashboard even with report grants
--     8. Company-specific rule beats Global (COM_ID IS NULL) rule
--     9. Page-level authorization (CAN_ACCESS_PAGE)
--    10. Required parameter validation & External URL parameter substitution
--
-- Note: Uses SAVEPOINT and ROLLBACK TO SAVEPOINT so no test data persists.
-- ============================================================================

SET DEFINE OFF
SET SERVEROUTPUT ON

DECLARE
    l_emp_super   NUMBER := 9999001;
    l_emp_hr      NUMBER := 9999002;
    l_emp_default NUMBER := 9999003;
    l_rep_apex    NUMBER;
    l_rep_ext     NUMBER;
    l_url         VARCHAR2(4000);
    l_pass        PLS_INTEGER := 0;
    l_fail        PLS_INTEGER := 0;

    PROCEDURE assert_eq(p_name IN VARCHAR2, p_actual IN VARCHAR2, p_expected IN VARCHAR2) IS
    BEGIN
        IF NVL(p_actual, '<NULL>') = NVL(p_expected, '<NULL>') THEN
            l_pass := l_pass + 1;
            DBMS_OUTPUT.PUT_LINE('[PASS] ' || p_name || ' => ' || NVL(p_actual, '<NULL>'));
        ELSE
            l_fail := l_fail + 1;
            DBMS_OUTPUT.PUT_LINE('[FAIL] ' || p_name || ' | expected=' || NVL(p_expected, '<NULL>') || ' actual=' || NVL(p_actual, '<NULL>'));
        END IF;
    END assert_eq;
BEGIN
    SAVEPOINT sp_rep_perm_test;

    -- Insert temporary test employees (using existing USER_GROUP IDs 1, 2, 0)
    INSERT INTO employees (id, emp_id, empid, f_name, l_name, com_id, user_grp, status)
    VALUES (l_emp_super,   'TST_SUPER_1', 9999001, 'Test', 'SuperAdmin', 1, 1, 1);

    INSERT INTO employees (id, emp_id, empid, f_name, l_name, com_id, user_grp, status)
    VALUES (l_emp_hr,      'TST_HR_1',    9999002, 'Test', 'HROfficer',  1, 2, 1);

    INSERT INTO employees (id, emp_id, empid, f_name, l_name, com_id, user_grp, status)
    VALUES (l_emp_default, 'TST_DEF_1',   9999003, 'Test', 'DefaultUsr', 1, 0, 1);

    -- Insert temporary test reports
    INSERT INTO reports (
        report_code, report_name, rep_typ, sl, status,
        target_type, page_no, open_mode, show_in_dashboard,
        use_employee, item_employee
    ) VALUES (
        'TST_APEX_REP', 'Test APEX Report', 'ATTENDANCE', 991, 'A',
        'APEX_PAGE', 9435, 'PREVIEW', 'Y',
        'R', 'P9435_EMPLOYEE'
    ) RETURNING report_id INTO l_rep_apex;

    INSERT INTO reports (
        report_code, report_name, rep_typ, sl, status,
        target_type, report_url, open_mode, show_in_dashboard,
        use_year_month, use_location
    ) VALUES (
        'TST_EXT_REP', 'Test External Jasper Report', 'PAYROLL', 992, 'A',
        'EXTERNAL_URL',
        'https://reports.local/run?dt={SINGLE_DATE}&ym={YEAR_MONTH}&loc={LOCATION}&com={COM_ID}',
        'NEW_TAB', 'Y',
        'R', 'O'
    ) RETURNING report_id INTO l_rep_ext;

    -- TEST 1: Super Admin automatic access
    assert_eq('T1a Super Admin report access',
        pkg_report_dashboard.can_access_report(l_emp_super, l_rep_apex, 1), 'Y');
    assert_eq('T1b Super Admin reason',
        pkg_report_dashboard.get_access_reason(l_emp_super, l_rep_apex, 1), 'SUPER_ADMIN');
    assert_eq('T1c Super Admin dashboard access',
        pkg_report_dashboard.can_show_dashboard(l_emp_super, 1), 'Y');

    -- TEST 2: Default user with no grants
    assert_eq('T2a Default user report denied',
        pkg_report_dashboard.can_access_report(l_emp_default, l_rep_apex, 1), 'N');
    assert_eq('T2b Default user dashboard denied',
        pkg_report_dashboard.can_show_dashboard(l_emp_default, 1), 'N');

    -- TEST 3: Grant report to HR group (ID = 2)
    pkg_report_dashboard.set_group_perm(
        p_user_grp_id => 2,
        p_report_id   => l_rep_apex,
        p_com_id      => NULL,
        p_can_view    => 'Y',
        p_actor_id    => l_emp_super
    );
    assert_eq('T3a HR group report allowed',
        pkg_report_dashboard.can_access_report(l_emp_hr, l_rep_apex, 1), 'Y');
    assert_eq('T3b HR group reason',
        pkg_report_dashboard.get_access_reason(l_emp_hr, l_rep_apex, 1), 'GROUP_ALLOW');
    assert_eq('T3c HR page 9435 allowed',
        pkg_report_dashboard.can_access_page(l_emp_hr, 9435, 1), 'Y');
    assert_eq('T3d HR dashboard auto-allowed',
        pkg_report_dashboard.can_show_dashboard(l_emp_hr, 1), 'Y');

    -- TEST 4: Employee DENY overrides Group ALLOW
    pkg_report_dashboard.set_emp_perm(
        p_emp_id      => l_emp_hr,
        p_report_id   => l_rep_apex,
        p_com_id      => NULL,
        p_access_mode => 'DENY',
        p_remarks     => 'Restricted for test',
        p_actor_id    => l_emp_super
    );
    assert_eq('T4a Employee DENY overrides Group ALLOW',
        pkg_report_dashboard.can_access_report(l_emp_hr, l_rep_apex, 1), 'N');
    assert_eq('T4b Employee DENY reason',
        pkg_report_dashboard.get_access_reason(l_emp_hr, l_rep_apex, 1), 'EMPLOYEE_DENY');
    assert_eq('T4c Page 9435 blocked after DENY',
        pkg_report_dashboard.can_access_page(l_emp_hr, 9435, 1), 'N');

    -- TEST 5: Employee ALLOW grants extra report to Default user + auto-enables Dashboard
    pkg_report_dashboard.set_emp_perm(
        p_emp_id      => l_emp_default,
        p_report_id   => l_rep_ext,
        p_com_id      => NULL,
        p_access_mode => 'ALLOW',
        p_actor_id    => l_emp_super
    );
    assert_eq('T5a Default user granted single report via Employee ALLOW',
        pkg_report_dashboard.can_access_report(l_emp_default, l_rep_ext, 1), 'Y');
    assert_eq('T5b Default user dashboard auto-enabled',
        pkg_report_dashboard.can_show_dashboard(l_emp_default, 1), 'Y');

    -- TEST 6: Expired Employee ALLOW is automatically ignored
    pkg_report_dashboard.set_emp_perm(
        p_emp_id      => l_emp_default,
        p_report_id   => l_rep_ext,
        p_com_id      => NULL,
        p_access_mode => 'ALLOW',
        p_valid_from  => TRUNC(SYSDATE) - 10,
        p_valid_to    => TRUNC(SYSDATE) - 1,
        p_actor_id    => l_emp_super
    );
    assert_eq('T6a Expired Employee ALLOW ignored',
        pkg_report_dashboard.can_access_report(l_emp_default, l_rep_ext, 1), 'N');

    -- TEST 7: Explicit Employee Dashboard DENY blocks dashboard even with report access
    pkg_report_dashboard.set_emp_perm(
        p_emp_id      => l_emp_default,
        p_report_id   => l_rep_ext,
        p_com_id      => NULL,
        p_access_mode => 'ALLOW',
        p_valid_from  => NULL,
        p_valid_to    => NULL,
        p_actor_id    => l_emp_super
    );
    pkg_report_dashboard.set_dashboard_access(
        p_scope_type  => 'EMPLOYEE',
        p_emp_id      => l_emp_default,
        p_com_id      => NULL,
        p_access_mode => 'DENY',
        p_remarks     => 'Dashboard hidden for test',
        p_actor_id    => l_emp_super
    );
    assert_eq('T7a Explicit Employee Dashboard DENY blocks dashboard',
        pkg_report_dashboard.can_show_dashboard(l_emp_default, 1), 'N');
    assert_eq('T7b Dashboard DENY reason',
        pkg_report_dashboard.get_dashboard_reason(l_emp_default, 1), 'EMPLOYEE_DASHBOARD_DENY');

    -- TEST 8: Company-specific override (COM_ID = 2) beats global (NULL)
    pkg_report_dashboard.set_emp_perm(
        p_emp_id      => l_emp_default,
        p_report_id   => l_rep_ext,
        p_com_id      => 2,
        p_access_mode => 'DENY',
        p_actor_id    => l_emp_super
    );
    assert_eq('T8a Allowed in Company 1 via Global ALLOW',
        pkg_report_dashboard.can_access_report(l_emp_default, l_rep_ext, 1), 'Y');
    assert_eq('T8b Denied in Company 2 via Company-Specific DENY',
        pkg_report_dashboard.can_access_report(l_emp_default, l_rep_ext, 2), 'N');

    -- TEST 9: External URL parameter template substitution (including Single Date)
    l_url := pkg_report_dashboard.build_report_url(
        p_emp_id      => l_emp_super,
        p_report_id   => l_rep_ext,
        p_com_id      => 1,
        p_single_date => '21-DEC-2026',
        p_year_month  => '202612',
        p_location    => '5'
    );
    assert_eq('T9 External URL template substitution',
        l_url, 'https://reports.local/run?dt=21-DEC-2026&ym=202612&loc=5&com=1');

    -- TEST 10: Required parameter validation raises -20400
    BEGIN
        l_url := pkg_report_dashboard.build_report_url(
            p_emp_id    => l_emp_super,
            p_report_id => l_rep_ext,
            p_com_id    => 1
        );
        assert_eq('T10 Required param error raised', 'NO_ERROR', 'ORA-20400');
    EXCEPTION
        WHEN OTHERS THEN
            assert_eq('T10 Required param error raised', TO_CHAR(SQLCODE), '-20400');
    END;

    ROLLBACK TO SAVEPOINT sp_rep_perm_test;

    DBMS_OUTPUT.PUT_LINE('==================================================');
    DBMS_OUTPUT.PUT_LINE('TEST SUMMARY: PASS=' || l_pass || ' | FAIL=' || l_fail);
    DBMS_OUTPUT.PUT_LINE('==================================================');

    IF l_fail > 0 THEN
        RAISE_APPLICATION_ERROR(-20999, 'One or more Report Permission tests failed.');
    END IF;
END;
/
