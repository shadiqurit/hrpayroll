-- Install after REQUEST_STATUS exists. Covers direct / APEX form deletes.
-- Allows deleting any request until final approval; blocks deleting approved requests.
CREATE OR REPLACE TRIGGER HRMS.trg_leave_request_delete
    BEFORE DELETE ON HRMS.leave_request
    FOR EACH ROW
DECLARE
    v_status             HRMS.LEAVE_REQUEST.LEAVE_STATUS%TYPE;
    v_request_status     HRMS.LEAVE_REQUEST.REQUEST_STATUS%TYPE;
    v_final_approved_cnt NUMBER;
BEGIN
    -- Read :OLD instead of querying the table being deleted.
    v_status         := UPPER(TRIM(:OLD.leave_status));
    v_request_status := UPPER(TRIM(:OLD.request_status));

    IF v_status = 'A' OR v_request_status = 'A' THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Approved leave requests cannot be deleted.'
        );
    END IF;

    IF v_status IS NULL OR v_status NOT IN ('P', 'D', 'F', 'R')
       OR v_request_status IS NULL OR v_request_status NOT IN ('D', 'F')
    THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Only leave requests before final approval can be deleted.'
        );
    END IF;

    SELECT COUNT(*)
      INTO v_final_approved_cnt
      FROM HRMS.leave_app_history
     WHERE leave_id = :OLD.leave_id
       AND (
               (UPPER(TRIM(approver_level)) IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
                AND UPPER(TRIM(approval_status)) = 'APPROVED')
            OR (UPPER(TRIM(approver_level)) = 'LEAVE_RECORD'
                AND UPPER(TRIM(approval_status)) = 'RECORDED')
           );

    IF v_final_approved_cnt > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Approved leave requests cannot be deleted because final approval has already been recorded.'
        );
    END IF;

    -- The FK stays enabled. Remove children before Oracle deletes the parent.
    DELETE FROM HRMS.leave_app_history
     WHERE leave_id = :OLD.leave_id;
END;
/
