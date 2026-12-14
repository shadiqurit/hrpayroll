-- ============================================================================
-- Page 488: After Submit Process (Approve / Forward / Reject / HRD Record)
-- Identical to Leave Page 422 (P_422 Update the next.sql).
-- Process Name: PROCESS_SHORT_LEAVE_ACTION
-- Type: Execute Code (PL/SQL)
-- Point: Processing / After Submit
-- When Button Pressed: (leave blank)
-- Server-side Condition (PL/SQL Expression):
--   apex_application.g_request IN ('SUBMIT_ACTION', 'RECORD')
--
-- Items:
--   P488_ID              : Hidden, Protected (SHORT_LEAVE_TOUR_REQ.ID)
--   P488_APPROVAL_STATUS : Select List (APPROVE / REJECT; Source = Null, Value Required = No)
--   P488_COMMENTS        : Textarea (optional for APPROVE/RECORD; required for REJECT)
-- Buttons:
--   SUBMIT_ACTION        : Approver submits selected APPROVE / REJECT action
--   RECORD               : HRD (LEAVE_RECORD) records already-approved request
-- ============================================================================
DECLARE
    l_action VARCHAR2(20);
BEGIN
    IF apex_application.g_request = 'SUBMIT_ACTION' THEN
        l_action := UPPER(TRIM(:P488_APPROVAL_STATUS));
        IF l_action IS NULL OR l_action NOT IN ('APPROVE', 'REJECT') THEN
            RAISE_APPLICATION_ERROR(-20810, 'অনুগ্রহ করে APPROVE অথবা REJECT নির্বাচন করুন।');
        END IF;
        IF l_action = 'REJECT' AND TRIM(:P488_COMMENTS) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20870, 'বাতিলের কারণ (Rejection Comments) প্রদান করা বাধ্যতামূলক।');
        END IF;
    ELSIF apex_application.g_request = 'RECORD' THEN
        l_action := 'RECORD';
    ELSE
        RAISE_APPLICATION_ERROR(-20810, 'Use SUBMIT_ACTION or RECORD.');
    END IF;

    HRMS.pkg_short_leave_approval.take_action(
        p_req_id     => TO_NUMBER(TRIM(:P488_ID)),
        p_company_id => :G_COM_ID,
        p_actor_id   => :USER_ID,
        p_action     => l_action,
        p_comments   => TRIM(:P488_COMMENTS)
    );
END;
