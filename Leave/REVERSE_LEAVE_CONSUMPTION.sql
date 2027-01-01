-- Trusted server API. Called by PKG_LEAVE_APPROVAL when HRD rejects an
-- approved leave application of any leave type (paid, unpaid/LWP, EC, etc.).
-- Caller owns COMMIT. Deletes the linked LEAVE_CONSUMPTION row (if posted) so
-- the employee's live balance is restored immediately and accurately.
CREATE OR REPLACE PROCEDURE HRMS.reverse_leave_consumption(
    p_leave_id   IN NUMBER,
    p_company_id IN NUMBER,
    p_actor_id   IN NUMBER
) AUTHID DEFINER IS
    l_request    leave_request%ROWTYPE;
    l_company    NUMBER;
    l_count      NUMBER;
    l_cons_empid NUMBER;
    l_cons_type  NUMBER;
    l_cons_year  NUMBER;
    l_cons_days  NUMBER;
    l_cons_com   NUMBER;
    l_has_linked BOOLEAN := FALSE;
    l_type       NUMBER;
    l_year       NUMBER;
    l_allocated  NUMBER := NULL;
    l_consumed   NUMBER;
BEGIN
    SAVEPOINT leave_reverse_start;

    SELECT * INTO l_request FROM leave_request WHERE leave_id = p_leave_id FOR UPDATE;
    SELECT com_id INTO l_company FROM employees WHERE id = l_request.empid;
    IF p_company_id IS NULL OR l_company IS NULL OR l_company <> p_company_id THEN
        RAISE_APPLICATION_ERROR(-20805, 'Request does not belong to the selected company.');
    END IF;
    IF NVL(l_request.leave_status, '#') <> 'A' OR NVL(l_request.request_status, '#') <> 'A' THEN
        RAISE_APPLICATION_ERROR(-20831, 'Only a final-approved request can have its consumption reversed by HRD.');
    END IF;

    SELECT COUNT(*) INTO l_count FROM employees WHERE id = p_actor_id AND status = 1;
    IF l_count <> 1 THEN
        RAISE_APPLICATION_ERROR(-20804, 'An active authenticated HRD employee is required.');
    END IF;

    -- Actor must be the effective active LEAVE_RECORD role holder (company-specific
    -- if configured for p_company_id, otherwise global company_id IS NULL) and assigned on this request.
    SELECT COUNT(*) INTO l_count FROM v_leave_roles r
     WHERE UPPER(TRIM(r.role_code)) = 'LEAVE_RECORD'
       AND UPPER(TRIM(r.active_yn)) = 'Y'
       AND r.id = p_actor_id
       AND (r.company_id = p_company_id
            OR (r.company_id IS NULL AND NOT EXISTS (
                SELECT 1 FROM v_leave_roles local_r
                 WHERE local_r.company_id = p_company_id
                   AND UPPER(TRIM(local_r.role_code)) = 'LEAVE_RECORD'
                   AND UPPER(TRIM(local_r.active_yn)) = 'Y')));
    IF l_count <> 1 THEN
        RAISE_APPLICATION_ERROR(-20839, 'Only the assigned active HRD recorder can reject an approved leave.');
    END IF;

    SELECT COUNT(*) INTO l_count FROM leave_app_history
     WHERE leave_id = p_leave_id
       AND com_id = p_company_id
       AND approver_level = 'LEAVE_RECORD'
       AND approver_id = p_actor_id
       AND approval_status IN ('PENDING', 'RECORDED');
    IF l_count <> 1 THEN
        RAISE_APPLICATION_ERROR(-20839, 'HRD record step is missing or not assigned to you for this request.');
    END IF;

    -- Inspect linked LEAVE_CONSUMPTION row (unique on LEAVE_ID).
    BEGIN
        SELECT empid, leave_type_id, consum_year, consumed_days, com_id
          INTO l_cons_empid, l_cons_type, l_cons_year, l_cons_days, l_cons_com
          FROM leave_consumption
         WHERE leave_id = p_leave_id
         FOR UPDATE;
        l_has_linked := TRUE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            l_has_linked := FALSE;
        WHEN TOO_MANY_ROWS THEN
            RAISE_APPLICATION_ERROR(-20835, 'Duplicate linked consumption rows require administrator review.');
    END;

    IF l_has_linked THEN
        IF l_cons_empid <> l_request.empid OR l_cons_com <> p_company_id THEN
            RAISE_APPLICATION_ERROR(-20835, 'Existing consumption does not match the approved request; review required.');
        END IF;
        l_type := l_cons_type;
        l_year := l_cons_year;
    ELSE
        -- Legacy approved request without linked consumption: resolve type safely
        -- (inactive/any type allowed) and guard against unlinked manual entries.
        l_year := EXTRACT(YEAR FROM l_request.l_start_date);
        BEGIN
            l_type := HRMS.fn_leave_type_id(l_request.leave_type, l_company, 0);
        EXCEPTION
            WHEN OTHERS THEN
                l_type := NULL;
        END;
        IF l_type IS NOT NULL THEN
            SELECT COUNT(*) INTO l_count FROM leave_consumption
             WHERE leave_id IS NULL AND empid = l_request.empid AND leave_type_id = l_type
               AND consumed_days = l_request.proposed_days
               AND TRUNC(NVL(start_date, consumption_date)) = TRUNC(l_request.l_start_date)
               AND (TRUNC(end_date) = TRUNC(l_request.l_end_date)
                    OR (end_date IS NULL AND TRUNC(l_request.l_start_date) = TRUNC(l_request.l_end_date)));
            IF l_count > 0 THEN
                RAISE_APPLICATION_ERROR(-20838, 'Matching unlinked manual consumption exists; remove/review it before rejecting this approved leave.');
            END IF;
        END IF;
    END IF;

    -- Lock allocation row if present (unpaid/unallocated types may not have one).
    IF l_type IS NOT NULL AND l_year IS NOT NULL THEN
        BEGIN
            SELECT allocated_days INTO l_allocated FROM leave_allocation
             WHERE empid = l_request.empid AND leave_type_id = l_type AND allocation_year = l_year
             FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                l_allocated := NULL;
            WHEN TOO_MANY_ROWS THEN
                RAISE_APPLICATION_ERROR(-20834, 'Duplicate allocation rows require administrator review.');
        END;
    END IF;

    IF l_has_linked THEN
        DELETE FROM leave_consumption WHERE leave_id = p_leave_id;
        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(-20835, 'Unable to reverse linked leave consumption; review required.');
        END IF;
    END IF;

    IF l_type IS NOT NULL AND l_year IS NOT NULL THEN
        SELECT NVL(SUM(consumed_days), 0) INTO l_consumed FROM leave_consumption
         WHERE empid = l_request.empid AND leave_type_id = l_type AND consum_year = l_year;
        UPDATE leave_request
           SET leave_balance = CASE WHEN l_allocated IS NOT NULL THEN l_allocated - l_consumed ELSE 0 END,
               leave_taken   = l_consumed,
               upd_date      = SYSDATE,
               upd_by        = p_actor_id
         WHERE leave_id = p_leave_id;
    END IF;
EXCEPTION WHEN OTHERS THEN
    ROLLBACK TO leave_reverse_start;
    RAISE;
END reverse_leave_consumption;
/
