-- ============================================================================
-- Report Calling Dashboard & Permission System
-- File: 03_seed_reports_and_permissions.sql
-- Purpose:
--   Idempotently seed REPORTS with existing HR/Attendance/Leave APEX reports
--   and grant sensible initial User Group permissions (from USER_GROUP.sql).
--   Safe to re-run without creating duplicate rows.
-- ============================================================================

SET DEFINE OFF
SET SERVEROUTPUT ON

DECLARE
    PROCEDURE upsert_report(
        p_code            IN VARCHAR2,
        p_name            IN VARCHAR2,
        p_desc            IN VARCHAR2,
        p_typ             IN VARCHAR2,
        p_sl              IN NUMBER,
        p_icon            IN VARCHAR2,
        p_color           IN VARCHAR2,
        p_page_no         IN NUMBER,
        p_open_mode       IN VARCHAR2 DEFAULT 'PREVIEW',
        p_use_single_date IN VARCHAR2 DEFAULT 'N',
        p_use_date_range  IN VARCHAR2 DEFAULT 'N',
        p_use_year_month  IN VARCHAR2 DEFAULT 'N',
        p_use_year_range  IN VARCHAR2 DEFAULT 'N',
        p_use_location    IN VARCHAR2 DEFAULT 'N',
        p_use_department  IN VARCHAR2 DEFAULT 'N',
        p_use_employee    IN VARCHAR2 DEFAULT 'N',
        p_use_category    IN VARCHAR2 DEFAULT 'N',
        p_item_single_date IN VARCHAR2 DEFAULT NULL,
        p_item_from_date  IN VARCHAR2 DEFAULT NULL,
        p_item_to_date    IN VARCHAR2 DEFAULT NULL,
        p_item_year_month IN VARCHAR2 DEFAULT NULL,
        p_item_from_year  IN VARCHAR2 DEFAULT NULL,
        p_item_to_year    IN VARCHAR2 DEFAULT NULL,
        p_item_location   IN VARCHAR2 DEFAULT NULL,
        p_item_department IN VARCHAR2 DEFAULT NULL,
        p_item_employee   IN VARCHAR2 DEFAULT NULL,
        p_item_category   IN VARCHAR2 DEFAULT NULL
    ) IS
    BEGIN
        MERGE INTO reports t
        USING (SELECT UPPER(TRIM(p_code)) AS report_code FROM DUAL) s
           ON (UPPER(TRIM(t.report_code)) = s.report_code)
        WHEN MATCHED THEN
            UPDATE SET
                t.report_name       = p_name,
                t.description       = p_desc,
                t.rep_typ           = p_typ,
                t.sl                = p_sl,
                t.status            = NVL(t.status, 'A'),
                t.icon_class        = p_icon,
                t.badge_color       = p_color,
                t.target_type       = 'APEX_PAGE',
                t.page_no           = p_page_no,
                t.open_mode         = p_open_mode,
                t.show_in_dashboard = 'Y',
                t.use_single_date   = p_use_single_date,
                t.use_date_range    = p_use_date_range,
                t.use_year_month    = p_use_year_month,
                t.use_year_range    = p_use_year_range,
                t.use_location      = p_use_location,
                t.use_department    = p_use_department,
                t.use_employee      = p_use_employee,
                t.use_category      = p_use_category,
                t.item_single_date  = p_item_single_date,
                t.item_from_date    = p_item_from_date,
                t.item_to_date      = p_item_to_date,
                t.item_year_month   = p_item_year_month,
                t.item_from_year    = p_item_from_year,
                t.item_to_year      = p_item_to_year,
                t.item_location     = p_item_location,
                t.item_department   = p_item_department,
                t.item_employee     = p_item_employee,
                t.item_category     = p_item_category,
                t.upd_date          = SYSDATE
        WHEN NOT MATCHED THEN
            INSERT (
                report_code, report_name, description, rep_typ, sl, status,
                icon_class, badge_color, target_type, page_no, open_mode,
                show_in_dashboard,
                use_single_date, use_date_range, use_year_month, use_year_range,
                use_location, use_department, use_employee, use_category,
                item_single_date, item_from_date, item_to_date, item_year_month,
                item_from_year, item_to_year,
                item_location, item_department, item_employee, item_category,
                ent_date
            ) VALUES (
                s.report_code, p_name, p_desc, p_typ, p_sl, 'A',
                p_icon, p_color, 'APEX_PAGE', p_page_no, p_open_mode,
                'Y',
                p_use_single_date, p_use_date_range, p_use_year_month, p_use_year_range,
                p_use_location, p_use_department, p_use_employee, p_use_category,
                p_item_single_date, p_item_from_date, p_item_to_date, p_item_year_month,
                p_item_from_year, p_item_to_year,
                p_item_location, p_item_department, p_item_employee, p_item_category,
                SYSDATE
            );
    END upsert_report;

    PROCEDURE grant_group_by_code(
        p_grp_id IN NUMBER,
        p_code   IN VARCHAR2
    ) IS
        l_grp_cnt NUMBER;
        l_rep_id  NUMBER;
    BEGIN
        SELECT COUNT(*) INTO l_grp_cnt FROM user_group WHERE id = p_grp_id;
        IF l_grp_cnt = 0 THEN
            RETURN;
        END IF;

        SELECT report_id
          INTO l_rep_id
          FROM reports
         WHERE UPPER(TRIM(report_code)) = UPPER(TRIM(p_code));

        pkg_report_dashboard.set_group_perm(
            p_user_grp_id => p_grp_id,
            p_report_id   => l_rep_id,
            p_com_id      => NULL,
            p_can_view    => 'Y',
            p_can_export  => 'Y',
            p_remarks     => 'Initial seed permission'
        );
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            NULL;
    END grant_group_by_code;
BEGIN
    --------------------------------------------------------------------------
    -- 0. Seed REPORT_MODULE Lookup Table
    --------------------------------------------------------------------------
    FOR m IN (
        SELECT 'Attendance' AS mname, 'ATTENDANCE' AS mcode, 'Daily, monthly, manual attendance, short leave and short tour reports' AS mdesc FROM DUAL UNION ALL
        SELECT 'Leave',               'LEAVE',               'Leave availed, yearly summary, balance, and leave details reports'        FROM DUAL UNION ALL
        SELECT 'Payroll',             'PAYROLL',             'Salary sheets, payslips, allowances, deductions, and bank advice reports' FROM DUAL UNION ALL
        SELECT 'HR',                  'HR',                  'Employee profile, increment, promotion, confirmation, and contract reports' FROM DUAL UNION ALL
        SELECT 'Letter',              'LETTER',              'Appointment, confirmation, increment, promotion, and contract letters'    FROM DUAL UNION ALL
        SELECT 'General',             'GENERAL',             'General administrative and miscellaneous reports'                           FROM DUAL
    ) LOOP
        MERGE INTO report_module t
        USING (SELECT m.mcode AS module_code FROM DUAL) s
           ON (UPPER(TRIM(t.module_code)) = UPPER(TRIM(s.module_code)))
        WHEN MATCHED THEN
            UPDATE SET t.module_name = m.mname,
                       t.description = NVL(t.description, m.mdesc),
                       t.upd_date    = SYSDATE
        WHEN NOT MATCHED THEN
            INSERT (module_name, module_code, description, status, ent_date)
            VALUES (m.mname, m.mcode, m.mdesc, '1', SYSDATE);
    END LOOP;

    --------------------------------------------------------------------------
    -- 1. Attendance Reports
    --------------------------------------------------------------------------
    upsert_report(
        p_code             => 'ATT_DAILY_STATUS',
        p_name             => 'Attendance Daily Status',
        p_desc             => 'Single-date daily attendance status report (Present, Late, Absent, Leave, Tour) by location and department.',
        p_typ              => 'ATTENDANCE',
        p_sl               => 5,
        p_icon             => 'fa-calendar-o',
        p_color            => 'cyan',
        p_page_no          => 445,
        p_open_mode        => 'PREVIEW',
        p_use_single_date  => 'R',
        p_use_location     => 'O',
        p_use_department   => 'O',
        p_item_single_date => 'P445_DATE',
        p_item_location    => 'P445_LOCATION',
        p_item_department  => 'P445_DEPARTMENT'
    );

    upsert_report(
        p_code            => 'ATT_MONTHLY_SUMMARY',
        p_name            => 'Monthly Attendance Summary',
        p_desc            => 'Location & department-wise monthly attendance matrix (Present, Absent, Leave, Tour, Holiday, Short Leave/Tour).',
        p_typ             => 'ATTENDANCE',
        p_sl              => 10,
        p_icon            => 'fa-calendar-check-o',
        p_color           => 'blue',
        p_page_no         => 435,
        p_open_mode       => 'PREVIEW',
        p_use_year_month  => 'R',
        p_use_location    => 'O',
        p_use_department  => 'O',
        p_item_year_month => 'P435_YEAR_MONTH',
        p_item_location   => 'P435_LOCATION',
        p_item_department => 'P435_DEPARTMENT'
    );

    upsert_report(
        p_code            => 'ATT_SHORT_LEAVE_TOUR',
        p_name            => 'Short Leave / Short Tour List',
        p_desc            => 'Approved employee-wise short leave and short tour details with start/end time, hours, and remarks.',
        p_typ             => 'ATTENDANCE',
        p_sl              => 20,
        p_icon            => 'fa-clock-o',
        p_color           => 'cyan',
        p_page_no         => 438,
        p_open_mode       => 'PREVIEW',
        p_use_date_range  => 'O',
        p_use_location    => 'O',
        p_use_department  => 'O',
        p_use_employee    => 'O',
        p_use_category    => 'O',
        p_item_from_date  => 'P438_FROM_DATE',
        p_item_to_date    => 'P438_TO_DATE',
        p_item_location   => 'P438_LOCATION',
        p_item_department => 'P438_DEPARTMENT',
        p_item_employee   => 'P438_EMPLOYEE',
        p_item_category   => 'P438_REQ_CATEGORY'
    );

    upsert_report(
        p_code            => 'ATT_MANUAL_ATTENDANCE',
        p_name            => 'Manual Attendance Report',
        p_desc            => 'Employee-wise approved manual attendance entries with punch times, hours, and total manual days.',
        p_typ             => 'ATTENDANCE',
        p_sl              => 30,
        p_icon            => 'fa-hand-pointer-o',
        p_color           => 'amber',
        p_page_no         => 446,
        p_open_mode       => 'PREVIEW',
        p_use_date_range  => 'O',
        p_use_employee    => 'R',
        p_item_from_date  => 'P446_FDATE',
        p_item_to_date    => 'P446_TDATE',
        p_item_employee   => 'P446_EMLOYEE'
    );

    --------------------------------------------------------------------------
    -- 2. Leave Reports
    --------------------------------------------------------------------------
    upsert_report(
        p_code            => 'LV_AVAILED_REPORT',
        p_name            => 'Leave Availed Report',
        p_desc            => 'Month-wise or date-range summary of SL, CL, EL, Total Leave, and EL Encashment across employees.',
        p_typ             => 'LEAVE',
        p_sl              => 40,
        p_icon            => 'fa-calendar-minus-o',
        p_color           => 'emerald',
        p_page_no         => 436,
        p_open_mode       => 'PREVIEW',
        p_use_date_range  => 'O',
        p_use_year_month  => 'O',
        p_use_location    => 'O',
        p_use_department  => 'O',
        p_use_employee    => 'O',
        p_item_from_date  => 'P436_FROM_DATE',
        p_item_to_date    => 'P436_TO_DATE',
        p_item_year_month => 'P436_YEAR_MONTH',
        p_item_location   => 'P436_LOCATION',
        p_item_department => 'P436_DEPARTMENT',
        p_item_employee   => 'P436_EMPLOYEE'
    );

    upsert_report(
        p_code            => 'LV_EMP_DETAILS',
        p_name            => 'Employee Leave Details & Balance',
        p_desc            => 'Complete individual leave ledger covering EL carry-forward, CL/SL balances, encashment, and late deductions.',
        p_typ             => 'LEAVE',
        p_sl              => 50,
        p_icon            => 'fa-id-card-o',
        p_color           => 'violet',
        p_page_no         => 449,
        p_open_mode       => 'PREVIEW',
        p_use_employee    => 'R',
        p_item_employee   => 'P449_EMPLOYEE'
    );

    upsert_report(
        p_code            => 'LV_YEARLY_SUMMARY',
        p_name            => 'Employee Leave Yearly Summary',
        p_desc            => 'Year-by-year applied, pending, and approved leave breakdown for a selected employee.',
        p_typ             => 'LEAVE',
        p_sl              => 60,
        p_icon            => 'fa-bar-chart',
        p_color           => 'rose',
        p_page_no         => 434,
        p_open_mode       => 'PREVIEW',
        p_use_year_range  => 'O',
        p_use_employee    => 'R',
        p_item_from_year  => 'P434_FROM_YEAR',
        p_item_to_year    => 'P434_TO_YEAR',
        p_item_employee   => 'P434_EMPLOYEE'
    );

    --------------------------------------------------------------------------
    -- 3. HR & Lifecycle Registers
    --------------------------------------------------------------------------
    upsert_report(
        p_code            => 'HR_INCREMENT_REG',
        p_name            => 'Increment Register & Letters',
        p_desc            => 'View employee increment register and print batch/individual increment letters.',
        p_typ             => 'HR',
        p_sl              => 70,
        p_icon            => 'fa-line-chart',
        p_color           => 'emerald',
        p_page_no         => 501,
        p_open_mode       => 'NEW_TAB'
    );

    upsert_report(
        p_code            => 'HR_CONTRACT_RENEWAL',
        p_name            => 'Contract Renewal Register',
        p_desc            => 'Track contractual employee renewals, salary revisions, and renewal letters.',
        p_typ             => 'HR',
        p_sl              => 80,
        p_icon            => 'fa-refresh',
        p_color           => 'blue',
        p_page_no         => 520,
        p_open_mode       => 'NEW_TAB'
    );

    upsert_report(
        p_code            => 'HR_CONTRACT_EXT',
        p_name            => 'Contract Extension Register',
        p_desc            => 'Monitor contract extension history and generate extension letters.',
        p_typ             => 'HR',
        p_sl              => 90,
        p_icon            => 'fa-file-text-o',
        p_color           => 'slate',
        p_page_no         => 523,
        p_open_mode       => 'NEW_TAB'
    );

    --------------------------------------------------------------------------
    -- 4. Default Group Permissions (Super Admin = 1 has automatic full access)
    --    Groups: 2=HR, 3=Accounts, 4=CFO, 5=Director, 6=ED, 7=MD,
    --            8=Payroll, 9=IT Officer, 10=Admin
    --------------------------------------------------------------------------
    -- HR (2), IT Officer (9), Admin (10): Full seeded catalog
    FOR g IN (SELECT COLUMN_VALUE AS gid FROM TABLE(SYS.ODCINUMBERLIST(2, 9, 10))) LOOP
        grant_group_by_code(g.gid, 'ATT_DAILY_STATUS');
        grant_group_by_code(g.gid, 'ATT_MONTHLY_SUMMARY');
        grant_group_by_code(g.gid, 'ATT_SHORT_LEAVE_TOUR');
        grant_group_by_code(g.gid, 'ATT_MANUAL_ATTENDANCE');
        grant_group_by_code(g.gid, 'LV_AVAILED_REPORT');
        grant_group_by_code(g.gid, 'LV_EMP_DETAILS');
        grant_group_by_code(g.gid, 'LV_YEARLY_SUMMARY');
        grant_group_by_code(g.gid, 'HR_INCREMENT_REG');
        grant_group_by_code(g.gid, 'HR_CONTRACT_RENEWAL');
        grant_group_by_code(g.gid, 'HR_CONTRACT_EXT');
    END LOOP;

    -- Management (5=Director, 6=Executive Director, 7=Managing Director)
    FOR g IN (SELECT COLUMN_VALUE AS gid FROM TABLE(SYS.ODCINUMBERLIST(5, 6, 7))) LOOP
        grant_group_by_code(g.gid, 'ATT_DAILY_STATUS');
        grant_group_by_code(g.gid, 'ATT_MONTHLY_SUMMARY');
        grant_group_by_code(g.gid, 'ATT_SHORT_LEAVE_TOUR');
        grant_group_by_code(g.gid, 'LV_AVAILED_REPORT');
        grant_group_by_code(g.gid, 'LV_EMP_DETAILS');
        grant_group_by_code(g.gid, 'LV_YEARLY_SUMMARY');
        grant_group_by_code(g.gid, 'HR_INCREMENT_REG');
    END LOOP;

    -- Payroll (8), Accounts (3), CFO (4)
    FOR g IN (SELECT COLUMN_VALUE AS gid FROM TABLE(SYS.ODCINUMBERLIST(3, 4, 8))) LOOP
        grant_group_by_code(g.gid, 'ATT_DAILY_STATUS');
        grant_group_by_code(g.gid, 'ATT_MONTHLY_SUMMARY');
        grant_group_by_code(g.gid, 'LV_AVAILED_REPORT');
        grant_group_by_code(g.gid, 'LV_EMP_DETAILS');
        grant_group_by_code(g.gid, 'HR_INCREMENT_REG');
    END LOOP;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Seeded reports and default user group permissions successfully.');
END;
/
