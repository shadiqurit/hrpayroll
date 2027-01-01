-- Trusted server API. Called by PKG_LEAVE_APPROVAL when HRD changes the leave
-- type of an approved request while recording (or correcting a recorded leave).
-- Caller owns COMMIT. Locks parent request, consumption, and both allocation
-- rows in ascending LEAVE_TYPE_ID order to prevent deadlocks.
-- Restores the original type's live balance automatically by updating
-- LEAVE_CONSUMPTION.LEAVE_TYPE_ID in place (preserving UK_LEAVE_CONSUM_REQUEST).
-- Paid target types (IS_PAID = 'Y') enforce allocation and balance; unpaid
-- target types (IS_PAID = 'N', e.g. LWP) do not require allocation.
CREATE OR REPLACE PROCEDURE HRMS.reclassify_leave_consumption(
    p_leave_id       IN  NUMBER,
    p_company_id     IN  NUMBER,
    p_actor_id       IN  NUMBER,
    p_new_leave_type IN  VARCHAR2,
    p_old_code       OUT VARCHAR2,
    p_new_code       OUT VARCHAR2,
    p_changed        OUT NUMBER
) AUTHID DEFINER IS
    l_request        leave_request%ROWTYPE;
    l_company        NUMBER;
    l_old_type       NUMBER;
    l_new_type       NUMBER;
    l_old_short      VARCHAR2(10);
    l_new_short      VARCHAR2(10);
    l_new_is_paid    CHAR(1);
    l_year           NUMBER;
    l_first_type     NUMBER;
    l_second_type    NUMBER;
    l_lock_alloc     NUMBER;
    l_dummy_found    BOOLEAN := FALSE;
    l_new_allocated  NUMBER;
    l_new_has_alloc  BOOLEAN := FALSE;
    l_new_consumed   NUMBER;
    l_count          NUMBER;
    l_matches        NUMBER;
    l_has_linked     BOOLEAN := FALSE;
    l_orig_code      VARCHAR2(30);
    l_arrow_pos      PLS_INTEGER;
    l_app_leave_typ  VARCHAR2(30);

    PROCEDURE lock_allocation(
        p_empid        IN  NUMBER,
        p_type_id      IN  NUMBER,
        p_year         IN  NUMBER,
        p_alloc_days   OUT NUMBER,
        p_found        OUT BOOLEAN
    ) IS
    BEGIN
        SELECT allocated_days INTO p_alloc_days FROM leave_allocation
         WHERE empid = p_empid AND leave_type_id = p_type_id AND allocation_year = p_year
         FOR UPDATE;
        p_found := TRUE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            p_alloc_days := NULL;
            p_found := FALSE;
        WHEN TOO_MANY_ROWS THEN
            RAISE_APPLICATION_ERROR(-20834, 'Duplicate allocation rows require administrator review.');
    END;
BEGIN
    SAVEPOINT leave_reclassify_start;
    p_changed := 0;

    SELECT * INTO l_request FROM leave_request WHERE leave_id = p_leave_id FOR UPDATE;
    SELECT com_id INTO l_company FROM employees WHERE id = l_request.empid;
    IF p_company_id IS NULL OR l_company IS NULL OR l_company <> p_company_id
       OR NVL(l_request.leave_status, '#') <> 'A'
       OR NVL(l_request.request_status, '#') <> 'A' THEN
        RAISE_APPLICATION_ERROR(-20831, 'Only a final-approved request in the selected company can be reclassified.');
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
        RAISE_APPLICATION_ERROR(-20839, 'Only the assigned active HRD recorder can change the leave type.');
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

    IF l_request.l_start_date IS NULL OR l_request.l_end_date IS NULL
       OR TRUNC(l_request.l_end_date) < TRUNC(l_request.l_start_date)
       OR l_request.proposed_days IS NULL OR l_request.proposed_days <= 0
       OR l_request.proposed_days <> TRUNC(l_request.proposed_days) THEN
        RAISE_APPLICATION_ERROR(-20826, 'Valid leave dates and positive whole-number proposed days are required.');
    END IF;

    IF TRIM(p_new_leave_type) IS NULL THEN
        RAISE_APPLICATION_ERROR(-20832, 'A valid target leave type is required.');
    END IF;

    l_new_type := HRMS.fn_leave_type_id(p_new_leave_type, l_company, 1);
    SELECT UPPER(TRIM(short_code)), NVL(UPPER(TRIM(is_paid)), 'Y')
      INTO l_new_short, l_new_is_paid
      FROM leave_types
     WHERE lt_id = l_new_type;

    l_old_type := HRMS.fn_leave_type_id(l_request.leave_type, l_company, 0);
    SELECT UPPER(TRIM(short_code))
      INTO l_old_short
      FROM leave_types
     WHERE lt_id = l_old_type;

    p_old_code := NVL(l_old_short, TO_CHAR(l_old_type));
    p_new_code := NVL(l_new_short, TO_CHAR(l_new_type));

    IF l_new_type = l_old_type THEN
        p_changed := 0;
        RETURN;
    END IF;

    IF l_old_short = 'EC' OR l_new_short = 'EC' THEN
        RAISE_APPLICATION_ERROR(-20839, 'EL Encashment (EC) cannot be changed to or from a regular leave type.');
    END IF;

    l_year := EXTRACT(YEAR FROM l_request.l_start_date);

    -- Acquire allocation locks in deterministic ascending LEAVE_TYPE_ID order
    -- to prevent deadlocks between concurrent opposite reclassifications.
    l_first_type  := LEAST(l_old_type, l_new_type);
    l_second_type := GREATEST(l_old_type, l_new_type);

    IF l_first_type = l_new_type THEN
        lock_allocation(l_request.empid, l_first_type, l_year, l_new_allocated, l_new_has_alloc);
        lock_allocation(l_request.empid, l_second_type, l_year, l_lock_alloc, l_dummy_found);
    ELSE
        lock_allocation(l_request.empid, l_first_type, l_year, l_lock_alloc, l_dummy_found);
        lock_allocation(l_request.empid, l_second_type, l_year, l_new_allocated, l_new_has_alloc);
    END IF;

    IF l_new_is_paid = 'Y' AND NOT l_new_has_alloc THEN
        RAISE_APPLICATION_ERROR(-20834, 'No allocation exists for this employee, target leave type ('
            || p_new_code || '), and start year.');
    END IF;

    -- Inspect existing linked consumption row for this approved request.
    SELECT COUNT(*), COUNT(CASE
               WHEN empid = l_request.empid AND leave_type_id = l_old_type
                AND consumed_days = l_request.proposed_days AND consum_year = l_year
                AND TRUNC(start_date) = TRUNC(l_request.l_start_date)
                AND TRUNC(end_date) = TRUNC(l_request.l_end_date)
                AND com_id = p_company_id THEN 1 END)
      INTO l_count, l_matches
      FROM leave_consumption
     WHERE leave_id = p_leave_id;

    IF l_count > 0 THEN
        IF l_count <> 1 OR l_matches <> 1 THEN
            RAISE_APPLICATION_ERROR(-20835, 'Existing consumption does not match the approved request; review required.');
        END IF;
        l_has_linked := TRUE;
    ELSE
        -- Guard legacy approved requests against double-counting unlinked manual rows.
        SELECT COUNT(*) INTO l_count FROM leave_consumption
         WHERE leave_id IS NULL AND empid = l_request.empid AND leave_type_id = l_old_type
           AND consumed_days = l_request.proposed_days
           AND TRUNC(NVL(start_date, consumption_date)) = TRUNC(l_request.l_start_date)
           AND (TRUNC(end_date) = TRUNC(l_request.l_end_date)
                OR (end_date IS NULL AND TRUNC(l_request.l_start_date) = TRUNC(l_request.l_end_date)));
        IF l_count > 0 THEN
            RAISE_APPLICATION_ERROR(-20838, 'Matching unlinked consumption exists for original leave type; review/link it before changing leave type.');
        END IF;
    END IF;

    -- Guard against an unlinked manual consumption row already sitting under the target type.
    SELECT COUNT(*) INTO l_count FROM leave_consumption
     WHERE leave_id IS NULL AND empid = l_request.empid AND leave_type_id = l_new_type
       AND consumed_days = l_request.proposed_days
       AND TRUNC(NVL(start_date, consumption_date)) = TRUNC(l_request.l_start_date)
       AND (TRUNC(end_date) = TRUNC(l_request.l_end_date)
            OR (end_date IS NULL AND TRUNC(l_request.l_start_date) = TRUNC(l_request.l_end_date)));
    IF l_count > 0 THEN
        RAISE_APPLICATION_ERROR(-20838, 'Matching unlinked consumption already exists for target leave type ('
            || p_new_code || '); review/link it before changing leave type.');
    END IF;

    -- Check available balance on the target paid leave type (old linked row is under l_old_type).
    SELECT NVL(SUM(consumed_days), 0) INTO l_new_consumed FROM leave_consumption
     WHERE empid = l_request.empid AND leave_type_id = l_new_type AND consum_year = l_year;
    IF l_new_is_paid = 'Y' AND l_request.proposed_days > l_new_allocated - l_new_consumed THEN
        RAISE_APPLICATION_ERROR(-20836, 'Insufficient leave balance for ' || p_new_code
            || '. Available: ' || (l_new_allocated - l_new_consumed)
            || ', requested: ' || l_request.proposed_days);
    END IF;

    IF l_has_linked THEN
        UPDATE leave_consumption
           SET leave_type_id = l_new_type,
               upd_date      = SYSDATE,
               upd_by        = p_actor_id
         WHERE leave_id = p_leave_id;
        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(-20835, 'Unable to update linked leave consumption; review required.');
        END IF;
    ELSE
        INSERT INTO leave_consumption
            (leave_id, empid, leave_type_id, consumed_days, consumption_date,
             start_date, end_date, ent_date, ent_by, com_id, consum_year)
        VALUES
            (p_leave_id, l_request.empid, l_new_type, l_request.proposed_days, SYSDATE,
             TRUNC(l_request.l_start_date), TRUNC(l_request.l_end_date),
             SYSDATE, p_actor_id, l_company, l_year);
    END IF;

    SELECT NVL(SUM(consumed_days), 0) INTO l_new_consumed FROM leave_consumption
     WHERE empid = l_request.empid AND leave_type_id = l_new_type AND consum_year = l_year;

    -- Preserve the original employee-applied code across repeated HRD corrections.
    l_arrow_pos := INSTR(NVL(l_request.app_leave_typ, ''), ' -> ');
    IF l_arrow_pos > 1 THEN
        l_orig_code := TRIM(SUBSTR(l_request.app_leave_typ, 1, l_arrow_pos - 1));
    ELSE
        l_orig_code := p_old_code;
    END IF;
    l_app_leave_typ := SUBSTR(l_orig_code || ' -> ' || p_new_code, 1, 30);

    UPDATE leave_request
       SET leave_type    = TO_CHAR(l_new_type),
           app_leave_typ = l_app_leave_typ,
           leave_balance = CASE WHEN l_new_allocated IS NOT NULL THEN l_new_allocated - l_new_consumed ELSE 0 END,
           leave_taken   = l_new_consumed,
           upd_date      = SYSDATE,
           upd_by        = p_actor_id
     WHERE leave_id = p_leave_id;

    p_changed := 1;
EXCEPTION WHEN OTHERS THEN
    ROLLBACK TO leave_reclassify_start;
    RAISE;
END reclassify_leave_consumption;
/
