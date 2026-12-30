-- Page 422: replace the old "Update the next" process with this block.
-- Install INSTALL_COMPANY_APPROVAL.sql and update Page 420 first.
-- P422_APPROVAL_STATUS: user action select list, APPROVE / REJECT return values.
-- Source = Null; no database column mapping/default. It is not stored status.
-- P422_LEAVE_TYPE: HRD-only select list (return value = numeric LEAVE_TYPES.LT_ID)
--   visible only when RECORD button is visible (same P_422 HRD record condition).
--   Source = P_422 HRD leave type default.sql; LOV = P_422 HRD leave type LOV.sql.
--   Do not map P422_LEAVE_TYPE to Form DML; the package updates LEAVE_REQUEST
--   and LEAVE_CONSUMPTION atomically when HRD changes the leave type during RECORD.
-- Submit buttons: SUBMIT_ACTION (selected approval action),
--   RECORD (HRD record / optional type change), HRD_REJECT (HRD reject any leave type).
-- After Submit, server-side condition type PL/SQL Expression:
-- apex_application.g_request IN ('SUBMIT_ACTION', 'RECORD', 'HRD_REJECT')
-- Exclude these requests from normal form DML.
-- USER_ID is the protected, server-established numeric EMPLOYEES.ID.
-- G_EMP_ID is a character employee/IPI code, not an approver/actor ID.
-- Add P422_COMMENTS (optional; maximum 300 bytes including automatic type-change note).
-- P422_APPROVER_ID/LEVEL/DID are display-only. The selected action grants no
-- authority: the package checks the actor and stored pending assignment.
-- RP recommendation activates all eligible final candidates and retains F/F.
-- ONE HOD/Plant Head/MD approval sets A/A and cancels alternatives.
-- Package posts consumption once at final approval and blocks insufficient balance.
-- HRD RECORD completes the audit step after the final decision and, if HRD
-- selects a different leave type, atomically reclassifies LEAVE_CONSUMPTION
-- (restoring the old type's balance and validating/debiting the new type).
-- HRD_REJECT rejects the approved leave of any type, reverses/deletes the
-- posted LEAVE_CONSUMPTION row (restoring live balance), and sets status R/F.
DECLARE
    l_action VARCHAR2(20);
BEGIN
    IF apex_application.g_request = 'SUBMIT_ACTION' THEN
        IF UPPER(TRIM(:P422_APPROVAL_STATUS)) IS NULL
           OR UPPER(TRIM(:P422_APPROVAL_STATUS)) NOT IN ('APPROVE', 'REJECT') THEN
            RAISE_APPLICATION_ERROR(-20810, 'Select APPROVE or REJECT.');
        END IF;
        l_action := UPPER(TRIM(:P422_APPROVAL_STATUS));
    ELSIF apex_application.g_request = 'RECORD' THEN
        l_action := 'RECORD';
    ELSIF apex_application.g_request = 'HRD_REJECT' THEN
        l_action := 'REJECT';
    ELSE
        RAISE_APPLICATION_ERROR(-20810, 'Use SUBMIT_ACTION, RECORD, or HRD_REJECT.');
    END IF;
    HRMS.pkg_leave_approval.take_action(
        p_leave_id   => :P422_LEAVE_ID,
        p_company_id => :G_COM_ID,
        p_actor_id   => :USER_ID,
        p_action     => l_action,
        p_comments   => :P422_COMMENTS,
        p_leave_type => CASE WHEN l_action = 'RECORD' THEN :P422_LEAVE_TYPE END
    );
END;
