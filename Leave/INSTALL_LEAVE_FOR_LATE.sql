-- SQL*Plus / SQLcl script connected as HRMS.
-- Installs LEAVE_FOR_LATE table, trigger, PKG_LEAVE_FOR_LATE, and V_LEAVE_FOR_LATE.
-- Safe to re-run: preserves existing LEAVE_FOR_LATE data. Oracle DDL commits.
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
    l_count NUMBER;
BEGIN
    IF USER <> 'HRMS' THEN
        RAISE_APPLICATION_ERROR(-20850, 'Connect as HRMS before installing LEAVE_FOR_LATE.');
    END IF;

    SELECT COUNT(*) INTO l_count
      FROM all_objects
     WHERE owner = 'HRMS'
       AND status = 'VALID'
       AND ((object_type = 'TABLE' AND object_name IN
                ('EMPLOYEES', 'LEAVE_TYPES', 'LEAVE_ALLOCATION', 'LEAVE_CONSUMPTION',
                 'ATTENDANCE_DETAILS', 'HR_EL_LEGACY_EVENT', 'MONTHLY_SALARY',
                 'MONTHLY_SALARY_ADJUSTMENT', 'EMP_SALARY_STRUCTURE', 'ALLOWANCE_HEAD'))
            OR (object_type = 'VIEW' AND object_name IN
                ('V_LEAVE_YEAR_BALANCE', 'V_EL_YEAR_BALANCE', 'V_EMP')));

    IF l_count < 13 THEN
        RAISE_APPLICATION_ERROR(-20858,
            'Missing prerequisite HRMS objects for LEAVE_FOR_LATE (ensure Leave & EL History modules are installed).');
    END IF;
END;
/

@@LEAVE_FOR_LATE.sql
@@PKG_LEAVE_FOR_LATE.sql
@@V_LEAVE_FOR_LATE.sql

DECLARE
    l_errors NUMBER;
BEGIN
    SELECT COUNT(*) INTO l_errors
      FROM all_errors
     WHERE owner = 'HRMS'
       AND attribute = 'ERROR'
       AND name IN ('TRG_LEAVE_FOR_LATE_BIU', 'PKG_LEAVE_FOR_LATE', 'V_LEAVE_FOR_LATE');

    IF l_errors > 0 THEN
        RAISE_APPLICATION_ERROR(-20859,
            'LEAVE_FOR_LATE compilation failed; check ALL_ERRORS.');
    END IF;
END;
/

PROMPT LEAVE_FOR_LATE module installed successfully.
WHENEVER SQLERROR CONTINUE NONE
