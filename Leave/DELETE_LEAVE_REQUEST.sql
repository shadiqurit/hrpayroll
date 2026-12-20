-- Install in the HRMS schema. Deletes one leave request until final approval.
-- Final-approved requests cannot be deleted. The caller controls COMMIT / ROLLBACK.
CREATE OR REPLACE PROCEDURE HRMS.delete_leave_request (
    p_leave_id IN NUMBER,
    p_actor_id IN NUMBER DEFAULT NULL
) IS
    v_empid              HRMS.LEAVE_REQUEST.EMPID%TYPE;
    v_status             HRMS.LEAVE_REQUEST.LEAVE_STATUS%TYPE;
    v_request_status     HRMS.LEAVE_REQUEST.REQUEST_STATUS%TYPE;
    v_final_approved_cnt NUMBER;
BEGIN
    SAVEPOINT delete_leave_request_start;

    IF p_leave_id IS NULL THEN
        RAISE_APPLICATION_ERROR(-20001, 'Leave ID is required.');
    END IF;

    -- Lock the request so its status cannot change during deletion.
    BEGIN
        SELECT empid, leave_status, request_status
          INTO v_empid, v_status, v_request_status
          FROM HRMS.leave_request
         WHERE leave_id = p_leave_id
           FOR UPDATE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20002, 'Leave request was not found.');
    END;

    -- Optional ownership check when the caller supplies the logged-in employee ID (:USER_ID).
    IF p_actor_id IS NOT NULL AND (v_empid IS NULL OR v_empid <> p_actor_id) THEN
        RAISE_APPLICATION_ERROR(-20005, 'You can only delete your own leave request.');
    END IF;

    v_status         := UPPER(TRIM(v_status));
    v_request_status := UPPER(TRIM(v_request_status));

    -- Final-approved requests cannot be deleted.
    IF v_status = 'A' OR v_request_status = 'A' THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Approved leave requests cannot be deleted. Current status: '
            || NVL(v_status, '(NULL)')
            || ', request stage: ' || NVL(v_request_status, '(NULL)')
        );
    END IF;

    -- Allow any request prior to final approval:
    -- P = pending, D = draft, F = forwarded (including RP-recommended), R = rejected.
    -- Request stage: D = Draft, F = Forwarded (A = Final is blocked above).
    IF v_status IS NULL OR v_status NOT IN ('P', 'D', 'F', 'R')
       OR v_request_status IS NULL OR v_request_status NOT IN ('D', 'F')
    THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Only leave requests before final approval can be deleted. Current status: '
            || NVL(v_status, '(NULL)')
            || ', request stage: ' || NVL(v_request_status, '(NULL)')
        );
    END IF;

    -- Defense in depth: block if a final approver already approved or HRD already recorded.
    -- RP recommendation (APPROVER_LEVEL = 'RP') is not final approval and remains deletable.
    SELECT COUNT(*)
      INTO v_final_approved_cnt
      FROM HRMS.leave_app_history
     WHERE leave_id = p_leave_id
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

    -- Remove all history for this request before deleting the parent row.
    DELETE FROM HRMS.leave_app_history
     WHERE leave_id = p_leave_id;

    DELETE FROM HRMS.leave_request
     WHERE leave_id = p_leave_id;
EXCEPTION
    WHEN OTHERS THEN
        -- Restore both tables if either delete fails; preserve earlier work.
        ROLLBACK TO delete_leave_request_start;
        RAISE;
END delete_leave_request;
/
