-- ============================================================================
-- SHORT LEAVE & SHORT TOUR MODULE
-- 03_PKG_SHORT_LEAVE_APPROVAL.sql
-- Package for Short Leave & Short Tour Lifecycle, Leave-Matched Approval
-- Routing (Optional RP -> One Eligible Higher-Tier Final Approver -> HRD Record),
-- and Attendance Late-In / Early-Out Coverage.
--
-- Time Semantics:
--   IN_TIME  = Start Time (Office Start for LATE_IN, Mid-Day Out for MID_DAY, Early Out for EARLY_OUT)
--   OUT_TIME = End Time   (Actual Arrival for LATE_IN, Return to Office for MID_DAY, Office End for EARLY_OUT)
--   Duration = OUT_TIME - IN_TIME (OUT_TIME > IN_TIME)
-- ============================================================================

CREATE OR REPLACE PACKAGE HRMS.pkg_short_leave_approval AUTHID DEFINER
IS
    -- Save Draft / Insert or Update Request
    PROCEDURE save_draft
    (
        p_id                IN OUT NUMBER,
        p_company_id        IN     NUMBER,
        p_actor_id          IN     NUMBER, -- Logged-in user numeric EMPLOYEES.ID
        p_empid             IN     NUMBER,
        p_req_category      IN     VARCHAR2, -- 'SHORT_LEAVE' or 'SHORT_TOUR'
        p_purpose_type      IN     VARCHAR2, -- 'PERSONAL' or 'OFFICIAL'
        p_req_date          IN     DATE,
        p_out_time          IN     DATE, -- End Time (Actual Arrival / Return from Short Leave / Office End Time)
        p_in_time           IN     DATE, -- Start Time (Office Start Time / Mid-Day Leave Out Time / Early Out Time)
        p_reason            IN     VARCHAR2,
        p_destination       IN     VARCHAR2 DEFAULT NULL,
        p_contact           IN     VARCHAR2 DEFAULT NULL,
        p_transport_mode    IN     VARCHAR2 DEFAULT NULL,
        p_is_expense_claim  IN     VARCHAR2 DEFAULT 'N',
        p_estimated_expense IN     NUMBER   DEFAULT 0,
        p_comments          IN     VARCHAR2 DEFAULT NULL,
        p_sl_mode           IN     VARCHAR2 DEFAULT 'MID_DAY' -- 'LATE_IN', 'MID_DAY', 'EARLY_OUT'
    );

    -- Helper: Auto-suggest Start (IN_TIME) / End (OUT_TIME) from ATTENDANCE_DETAILS
    PROCEDURE get_default_slot_times
    (
        p_empid      IN  NUMBER,
        p_req_date   IN  DATE,
        p_sl_mode    IN  VARCHAR2,
        p_from_time  OUT VARCHAR2, -- Maps to IN_TIME (Start Time)
        p_to_time    OUT VARCHAR2  -- Maps to OUT_TIME (End Time)
    );

    -- Apply Approved Short Leave Coverage to ATTENDANCE_DETAILS (covers LATE_IN / EARLY_OUT)
    PROCEDURE apply_attendance_coverage
    (
        p_req_id     IN NUMBER
    );

    -- Submit / Forward to Leave-Matched Approval Workflow (RP -> HOD/Plant Head/MD -> HRD Record)
    PROCEDURE submit_request
    (
        p_id         IN NUMBER,
        p_company_id IN NUMBER,
        p_actor_id   IN NUMBER
    );

    -- Leave-Style Action API (APPROVE / REJECT / RECORD) by Request ID
    PROCEDURE take_action
    (
        p_req_id     IN NUMBER,
        p_company_id IN NUMBER,
        p_actor_id   IN NUMBER,
        p_action     IN VARCHAR2, -- 'APPROVE', 'REJECT', or 'RECORD'
        p_comments   IN VARCHAR2 DEFAULT NULL
    );

    -- Approver / HRD Action by History Row ID (accepts APPROVE/APPROVED, REJECT/REJECTED, RECORD/RECORDED)
    PROCEDURE process_approval
    (
        p_history_id IN NUMBER,
        p_action     IN VARCHAR2,
        p_actor_id   IN NUMBER,
        p_comments   IN VARCHAR2 DEFAULT NULL
    );

    -- Cancel Request by Applicant (Draft or Pending Approval only)
    PROCEDURE cancel_request
    (
        p_id       IN NUMBER,
        p_actor_id IN NUMBER,
        p_reason   IN VARCHAR2
    );

    -- Delete Draft Request
    PROCEDURE delete_draft
    (
        p_id       IN NUMBER,
        p_actor_id IN NUMBER
    );

    -- Server-side Form Validation for APEX Page 486 (returns error text, or NULL if valid)
    FUNCTION validate_request
    (
        p_id                IN VARCHAR2,
        p_company_id        IN NUMBER,
        p_empid             IN NUMBER,
        p_req_category      IN VARCHAR2,
        p_req_date          IN VARCHAR2,
        p_in_time           IN VARCHAR2,
        p_out_time          IN VARCHAR2,
        p_reason            IN VARCHAR2,
        p_estimated_expense IN VARCHAR2 DEFAULT NULL
    ) RETURN VARCHAR2;
END pkg_short_leave_approval;
/

CREATE OR REPLACE PACKAGE BODY HRMS.pkg_short_leave_approval
IS
    TYPE t_step IS RECORD (
        step_no     NUMBER,
        role_code   VARCHAR2(50),
        employee_id NUMBER
    );
    TYPE t_route IS TABLE OF t_step INDEX BY PLS_INTEGER;

    -- Private helper: Get employee code
    FUNCTION get_emp_code(p_empid NUMBER) RETURN VARCHAR2 IS
        l_code VARCHAR2(30);
    BEGIN
        SELECT emp_id INTO l_code FROM HRMS.employees WHERE id = p_empid;
        RETURN l_code;
    EXCEPTION WHEN OTHERS THEN
        RETURN TO_CHAR(p_empid);
    END;

    -- Private helper: Lookup company approval role from V_LEAVE_ROLES (matches PKG_LEAVE_APPROVAL).
    -- Company-specific (company_id = p_company_id) takes precedence; global (company_id IS NULL) applies to all other companies.
    FUNCTION role_employee(
        p_company_id NUMBER,
        p_role       VARCHAR2,
        p_required   BOOLEAN DEFAULT TRUE
    ) RETURN NUMBER IS
        l_id NUMBER;
    BEGIN
        SELECT r.id
          INTO l_id
          FROM HRMS.v_leave_roles r
         WHERE UPPER(TRIM(r.role_code)) = p_role
           AND UPPER(TRIM(r.active_yn)) = 'Y'
           AND (r.company_id = p_company_id
                OR (r.company_id IS NULL AND NOT EXISTS (
                    SELECT 1
                      FROM HRMS.v_leave_roles local_r
                     WHERE local_r.company_id = p_company_id
                       AND UPPER(TRIM(local_r.role_code)) = p_role
                       AND UPPER(TRIM(local_r.active_yn)) = 'Y')));

        IF l_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20801, 'Approval role has no employee: ' || p_role);
        END IF;
        RETURN l_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            IF NOT p_required THEN RETURN NULL; END IF;
            RAISE_APPLICATION_ERROR(-20802, 'Missing active company approval role: ' || p_role);
        WHEN TOO_MANY_ROWS THEN
            RAISE_APPLICATION_ERROR(-20803, 'Multiple active employees for company approval role: ' || p_role);
    END;

    -- Private helper: Resolve latest active Reporting Person (RP) from EMP_RP.
    -- If multiple active assignments exist for the same applicant, only the last one is applied.
    FUNCTION reporting_person(p_empid NUMBER) RETURN NUMBER IS
        l_id NUMBER;
    BEGIN
        SELECT rep_person_id
          INTO l_id
          FROM (
                SELECT r.rep_person_id
                  FROM HRMS.emp_rp r
                 WHERE r.emp_id = p_empid
                   AND UPPER(TRIM(r.status)) IN ('ACTIVE', '1', 'Y')
                   AND r.rep_person_id IS NOT NULL
                 ORDER BY NVL(r.upd_date, r.ent_date) DESC NULLS LAST,
                          r.ent_date DESC NULLS LAST,
                          r.id DESC NULLS LAST
               )
         WHERE ROWNUM = 1;
        RETURN l_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN NULL;
    END;

    -- Private helper: Check if an employee holds active DEPT_HEAD role in V_LEAVE_ROLES
    FUNCTION is_v_dept_head(p_empid NUMBER, p_company_id NUMBER) RETURN BOOLEAN IS
        l_count NUMBER;
    BEGIN
        IF p_empid IS NULL THEN
            RETURN FALSE;
        END IF;

        SELECT COUNT(*)
          INTO l_count
          FROM HRMS.v_leave_roles v
         WHERE v.id = p_empid
           AND (p_company_id IS NULL OR v.company_id = p_company_id OR v.company_id IS NULL)
           AND UPPER(TRIM(v.role_code)) = 'DEPT_HEAD'
           AND UPPER(TRIM(v.active_yn)) = 'Y';

        RETURN l_count > 0;
    END;

    -- Private helper: Resolve active Department Head (HOD)
    --   1) HRMS.HOD matching applicant's DEPT_ID in applicant's company (status ACTIVE/1/Y)
    --   2) HRMS.HOD matching applicant's DEPT_ID across companies (only if unique active HOD)
    --   3) Fallback: applicant's active RP if that person holds DEPT_HEAD in V_LEAVE_ROLES
    FUNCTION department_head(p_empid NUMBER, p_company_id NUMBER, p_rp_id NUMBER DEFAULT NULL) RETURN NUMBER IS
        l_id      NUMBER;
        l_dept_id NUMBER;
    BEGIN
        SELECT dept_id INTO l_dept_id FROM HRMS.employees WHERE id = p_empid;

        IF l_dept_id IS NOT NULL THEN
            -- 1. Same-company active HOD for this department
            BEGIN
                SELECT h.hod_id
                  INTO l_id
                  FROM HRMS.hod h
                  JOIN HRMS.employees head_emp ON head_emp.id = h.hod_id
                 WHERE h.dept_id = l_dept_id
                   AND head_emp.com_id = p_company_id
                   AND head_emp.status = 1
                   AND UPPER(TRIM(h.status)) IN ('ACTIVE', '1', 'Y');
                RETURN l_id;
            EXCEPTION
                WHEN NO_DATA_FOUND THEN
                    NULL;
                WHEN TOO_MANY_ROWS THEN
                    RAISE_APPLICATION_ERROR(-20822, 'Multiple department heads for applicant company/department.');
            END;

            -- 2. Cross-company active HOD for this department (if unique)
            BEGIN
                SELECT h.hod_id
                  INTO l_id
                  FROM HRMS.hod h
                  JOIN HRMS.employees head_emp ON head_emp.id = h.hod_id
                 WHERE h.dept_id = l_dept_id
                   AND head_emp.status = 1
                   AND UPPER(TRIM(h.status)) IN ('ACTIVE', '1', 'Y');
                RETURN l_id;
            EXCEPTION
                WHEN NO_DATA_FOUND THEN
                    NULL;
                WHEN TOO_MANY_ROWS THEN
                    NULL;
            END;
        END IF;

        -- 3. Fallback: applicant's RP holds active DEPT_HEAD role in V_LEAVE_ROLES
        IF p_rp_id IS NOT NULL AND p_rp_id <> p_empid AND is_v_dept_head(p_rp_id, p_company_id) THEN
            RETURN p_rp_id;
        END IF;

        RETURN NULL;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN NULL;
    END;

    -- Private helper: Check if applicant is an active HOD (HRMS.HOD or V_LEAVE_ROLES DEPT_HEAD)
    FUNCTION is_department_head(p_empid NUMBER, p_company_id NUMBER) RETURN BOOLEAN IS
        l_count NUMBER;
    BEGIN
        SELECT COUNT(*)
          INTO l_count
          FROM HRMS.hod h
          JOIN HRMS.employees e ON e.id = h.hod_id
         WHERE h.hod_id = p_empid
           AND e.status = 1
           AND UPPER(TRIM(h.status)) IN ('ACTIVE', '1', 'Y');

        IF l_count > 0 THEN
            RETURN TRUE;
        END IF;

        RETURN is_v_dept_head(p_empid, p_company_id);
    END;

    PROCEDURE check_actor(p_actor_id NUMBER) IS
        l_count NUMBER;
    BEGIN
        SELECT COUNT(*)
          INTO l_count
          FROM HRMS.employees
         WHERE id = p_actor_id
           AND status = 1;
        IF l_count <> 1 THEN
            RAISE_APPLICATION_ERROR(-20804, 'An active authenticated employee is required.');
        END IF;
    END;

    PROCEDURE check_local_approver(p_empid NUMBER, p_company_id NUMBER) IS
        l_count NUMBER;
    BEGIN
        SELECT COUNT(*)
          INTO l_count
          FROM HRMS.employees
         WHERE id = p_empid
           AND com_id = p_company_id
           AND status = 1;
        IF l_count <> 1 THEN
            RAISE_APPLICATION_ERROR(-20823, 'RP/HOD must be an active employee in the applicant company.');
        END IF;
    END;

    -- Private helper: Build company-aware approval route:
    --   - COM_ID = 3 (Plant / API):
    --       * Ordinary employee / HOD -> optional RP -> PLANT_HEAD (or MD if RP is MD) -> HRD Record
    --       * PLANT_HEAD -> MANAGING_DIRECTOR -> HRD Record
    --   - COM_ID IN (1, 2) / Head Office & other companies:
    --       * Ordinary employee -> optional RP -> HOD ONLY (never bypasses HOD to Plant Head)
    --         - Exception: if RP is directly PLANT_HEAD or MD, routes to that approver
    --         - Fallback: if no HOD exists for dept, routes to PLANT_HEAD (if set) else MD
    --       * HOD applicant -> routes to PLANT_HEAD or MD based on RP (or company's configured Plant Head / MD)
    --       * PLANT_HEAD applicant -> MANAGING_DIRECTOR
    --   - Step 50: LEAVE_RECORD (required HRD recording after final approval)
    PROCEDURE build_route(
        p_empid      IN  NUMBER,
        p_company_id IN  NUMBER,
        p_route      OUT t_route
    ) IS
        l_rp     NUMBER;
        l_hod    NUMBER;
        l_plant  NUMBER;
        l_md     NUMBER;
        l_finals NUMBER := 0;
    BEGIN
        p_route.DELETE;
        p_route(1).step_no   := 10;
        p_route(1).role_code := 'RP';
        p_route(2).step_no   := 20;
        p_route(2).role_code := 'HOD';
        p_route(3).step_no   := 30;
        p_route(3).role_code := 'PLANT_HEAD';
        p_route(4).step_no   := 40;
        p_route(4).role_code := 'MANAGING_DIRECTOR';
        p_route(5).step_no   := 50;
        p_route(5).role_code := 'LEAVE_RECORD';

        l_rp                   := reporting_person(p_empid);
        l_plant                := role_employee(p_company_id, 'PLANT_HEAD', FALSE);
        l_md                   := role_employee(p_company_id, 'MANAGING_DIRECTOR', FALSE);
        l_hod                  := department_head(p_empid, p_company_id, l_rp);
        p_route(5).employee_id := role_employee(p_company_id, 'LEAVE_RECORD', TRUE);

        IF p_empid = l_md THEN
            RAISE_APPLICATION_ERROR(-20809, 'MD short leave/tour needs a separately configured higher approver; self-approval is not allowed.');
        ELSIF p_empid = l_plant THEN
            p_route(4).employee_id := l_md;
        ELSIF p_company_id = 3 THEN
            -- Plant / Factory company (COM_ID = 3): route to PLANT_HEAD (unless RP is directly MD)
            IF l_rp IS NOT NULL AND l_rp = l_md THEN
                p_route(4).employee_id := l_md;
            ELSIF l_plant IS NOT NULL THEN
                p_route(1).employee_id := l_rp;
                p_route(3).employee_id := l_plant;
            ELSIF l_hod IS NOT NULL AND l_hod <> p_empid THEN
                p_route(1).employee_id := l_rp;
                p_route(2).employee_id := l_hod;
            ELSE
                p_route(1).employee_id := l_rp;
                p_route(4).employee_id := l_md;
            END IF;
        ELSIF is_department_head(p_empid, p_company_id) THEN
            -- COM_ID 1, 2 (and others) HOD applicant: route to Plant Head or MD based on RP
            IF l_rp IS NOT NULL AND l_rp = l_md THEN
                p_route(4).employee_id := l_md;
            ELSIF l_rp IS NOT NULL AND l_rp = l_plant THEN
                p_route(3).employee_id := l_plant;
            ELSE
                p_route(1).employee_id := l_rp;
                p_route(3).employee_id := l_plant;
                p_route(4).employee_id := l_md;
            END IF;
        ELSE
            -- COM_ID 1, 2 (Head Office & other non-plant companies) ordinary employee:
            -- Go through HOD (do not bypass HOD to Plant Head), or to Plant Head / MD if RP points there or no HOD exists
            IF l_rp IS NOT NULL AND l_rp = l_md THEN
                p_route(4).employee_id := l_md;
            ELSIF l_rp IS NOT NULL AND l_rp = l_plant THEN
                p_route(3).employee_id := l_plant;
            ELSIF l_hod IS NOT NULL AND l_hod <> p_empid THEN
                p_route(1).employee_id := l_rp;
                p_route(2).employee_id := l_hod;
            ELSE
                p_route(1).employee_id := l_rp;
                IF l_plant IS NOT NULL THEN
                    p_route(3).employee_id := l_plant;
                ELSE
                    p_route(4).employee_id := l_md;
                END IF;
            END IF;
        END IF;

        -- One candidate per person, at their highest eligible final role; never self-approve.
        FOR i IN 2 .. 4 LOOP
            IF p_route(i).employee_id = p_empid THEN
                p_route(i).employee_id := NULL;
            END IF;
            FOR j IN i + 1 .. 4 LOOP
                IF p_route(i).employee_id = p_route(j).employee_id THEN
                    p_route(i).employee_id := NULL;
                END IF;
            END LOOP;
        END LOOP;

        -- An RP who also holds a final role acts once as a final approver.
        IF p_route(1).employee_id = p_empid THEN
            p_route(1).employee_id := NULL;
        END IF;
        FOR i IN 2 .. 4 LOOP
            IF p_route(i).employee_id IS NOT NULL THEN
                l_finals := l_finals + 1;
                IF p_route(1).employee_id = p_route(i).employee_id THEN
                    p_route(1).employee_id := NULL;
                END IF;
            END IF;
        END LOOP;

        IF l_finals = 0 THEN
            RAISE_APPLICATION_ERROR(-20830, 'At least one eligible higher-tier final approver must be configured.');
        END IF;

        FOR i IN 1 .. 5 LOOP
            IF p_route(i).employee_id IS NOT NULL THEN
                check_actor(p_route(i).employee_id);
            END IF;
        END LOOP;
    END build_route;

    -- Private helper: Verify saved approval history invariants (matches PKG_LEAVE_APPROVAL)
    PROCEDURE check_history(p_req_id NUMBER, p_company_id NUMBER) IS
        l_rec              HRMS.short_leave_tour_req%ROWTYPE;
        l_rp               NUMBER;
        l_rp_pending       NUMBER;
        l_rp_approved      NUMBER;
        l_rp_rejected      NUMBER;
        l_finals           NUMBER;
        l_final_waiting    NUMBER;
        l_final_pending    NUMBER;
        l_final_approved   NUMBER;
        l_final_rejected   NUMBER;
        l_final_cancelled  NUMBER;
        l_record_waiting   NUMBER;
        l_record_pending   NUMBER;
        l_record_done      NUMBER;
        l_record_cancelled NUMBER;
        l_valid            BOOLEAN := FALSE;
    BEGIN
        SELECT * INTO l_rec FROM HRMS.short_leave_tour_req WHERE id = p_req_id;

        SELECT COUNT(CASE WHEN approver_level = 'RP' THEN 1 END),
               COUNT(CASE WHEN approver_level = 'RP' AND approval_status = 'PENDING' THEN 1 END),
               COUNT(CASE WHEN approver_level = 'RP' AND approval_status = 'APPROVED' THEN 1 END),
               COUNT(CASE WHEN approver_level = 'RP' AND approval_status = 'REJECTED' THEN 1 END),
               COUNT(CASE WHEN approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR') THEN 1 END),
               COUNT(CASE WHEN approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR') AND approval_status = 'WAITING' THEN 1 END),
               COUNT(CASE WHEN approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR') AND approval_status = 'PENDING' THEN 1 END),
               COUNT(CASE WHEN approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR') AND approval_status = 'APPROVED' THEN 1 END),
               COUNT(CASE WHEN approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR') AND approval_status = 'REJECTED' THEN 1 END),
               COUNT(CASE WHEN approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR') AND approval_status = 'CANCELLED' THEN 1 END),
               COUNT(CASE WHEN approver_level = 'LEAVE_RECORD' AND approval_status = 'WAITING' THEN 1 END),
               COUNT(CASE WHEN approver_level = 'LEAVE_RECORD' AND approval_status = 'PENDING' THEN 1 END),
               COUNT(CASE WHEN approver_level = 'LEAVE_RECORD' AND approval_status = 'RECORDED' THEN 1 END),
               COUNT(CASE WHEN approver_level = 'LEAVE_RECORD' AND approval_status = 'CANCELLED' THEN 1 END)
          INTO l_rp, l_rp_pending, l_rp_approved, l_rp_rejected,
               l_finals, l_final_waiting, l_final_pending, l_final_approved,
               l_final_rejected, l_final_cancelled,
               l_record_waiting, l_record_pending, l_record_done, l_record_cancelled
          FROM HRMS.short_leave_app_history
         WHERE req_id = p_req_id
           AND com_id = p_company_id;

        IF l_rec.status = 'P' AND l_rec.request_status = 'F' THEN
            l_valid := l_finals >= 1 AND l_record_waiting = 1 AND
                ((l_rp_pending = 1 AND l_final_waiting = l_finals)
                 OR (l_rp = l_rp_approved AND l_final_pending = l_finals));
        ELSIF l_rec.status = 'A' AND l_rec.request_status = 'A' THEN
            l_valid := l_finals >= 1 AND l_rp = l_rp_approved AND l_final_approved = 1
                AND l_final_cancelled = l_finals - 1
                AND l_record_pending + l_record_done = 1;
        ELSIF l_rec.status = 'R' AND l_rec.request_status IN ('R', 'F') THEN
            l_valid := l_record_cancelled = 1 AND
                ((l_rp_rejected = 1 AND l_final_cancelled = l_finals)
                 OR (l_rp = l_rp_approved AND l_final_rejected = 1
                     AND l_final_cancelled = l_finals - 1));
        END IF;

        IF NOT l_valid THEN
            RAISE_APPLICATION_ERROR(-20820, 'Approval steps or request status are inconsistent; administrator review required.');
        END IF;
    END check_history;

    -- ========================================================================
    -- 1. SAVE DRAFT
    -- ========================================================================
    PROCEDURE save_draft
    (
        p_id                IN OUT NUMBER,
        p_company_id        IN     NUMBER,
        p_actor_id          IN     NUMBER,
        p_empid             IN     NUMBER,
        p_req_category      IN     VARCHAR2,
        p_purpose_type      IN     VARCHAR2,
        p_req_date          IN     DATE,
        p_out_time          IN     DATE,
        p_in_time           IN     DATE,
        p_reason            IN     VARCHAR2,
        p_destination       IN     VARCHAR2 DEFAULT NULL,
        p_contact           IN     VARCHAR2 DEFAULT NULL,
        p_transport_mode    IN     VARCHAR2 DEFAULT NULL,
        p_is_expense_claim  IN     VARCHAR2 DEFAULT 'N',
        p_estimated_expense IN     NUMBER   DEFAULT 0,
        p_comments          IN     VARCHAR2 DEFAULT NULL,
        p_sl_mode           IN     VARCHAR2 DEFAULT 'MID_DAY'
    )
    IS
        l_emp_code VARCHAR2(30);
        l_minutes  NUMBER := 0;
        l_display  VARCHAR2(30);
        l_sl_mode  VARCHAR2(20) := NVL(UPPER(TRIM(p_sl_mode)), 'MID_DAY');
    BEGIN
        -- Basic validations
        IF p_empid IS NULL THEN
            RAISE_APPLICATION_ERROR(-20851, 'Employee ID is required.');
        END IF;
        IF l_sl_mode NOT IN ('LATE_IN', 'MID_DAY', 'EARLY_OUT') THEN
            RAISE_APPLICATION_ERROR(-20863, 'Invalid short leave slot mode. Use LATE_IN, MID_DAY, or EARLY_OUT.');
        END IF;
        IF p_req_date IS NULL THEN
            RAISE_APPLICATION_ERROR(-20852, 'Leave / Tour Date is required.');
        END IF;
        IF p_in_time IS NULL OR p_out_time IS NULL THEN
            RAISE_APPLICATION_ERROR(-20853, 'In Time (Start Time) and Out Time (End Time) are required.');
        END IF;
        IF p_out_time <= p_in_time THEN
            RAISE_APPLICATION_ERROR(-20854, 'Out Time (End Time) must be greater than In Time (Start Time).');
        END IF;
        IF TRIM(p_reason) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20855, 'Reason / Purpose is required.');
        END IF;

        -- Strict Monthly Quota Check: Max 3 allowed short leaves per month (all conditions, Short Leave only)
        HRMS.pr_validate_sl_quota(
            p_empid        => p_empid,
            p_req_date     => p_req_date,
            p_req_category => p_req_category,
            p_purpose_type => NULL,
            p_exclude_id   => p_id,
            p_max_allowed  => 3
        );

        -- Duration calculation (IN_TIME = Start Time, OUT_TIME = End Time)
        l_minutes  := ROUND((p_out_time - p_in_time) * 24 * 60);
        l_display  := TRUNC(l_minutes / 60) || ' hr ' || MOD(l_minutes, 60) || ' min';
        l_emp_code := get_emp_code(p_empid);

        IF p_id IS NULL THEN
            -- INSERT NEW DRAFT
            INSERT INTO HRMS.short_leave_tour_req
            (
                empid, empcode, com_id, req_category, purpose_type, sl_mode,
                req_date, out_time, in_time, duration_minutes, duration_display,
                reason_purpose, destination_place, contact_during_abs,
                transport_mode, is_expense_claim, estimated_expense,
                status, request_status, current_stage,
                ent_date, ent_by, comments
            )
            VALUES
            (
                p_empid, l_emp_code, p_company_id, p_req_category, p_purpose_type, l_sl_mode,
                TRUNC(p_req_date), p_out_time, p_in_time, l_minutes, l_display,
                p_reason,
                CASE WHEN p_req_category = 'SHORT_TOUR' THEN p_destination ELSE NULL END,
                p_contact,
                CASE WHEN p_req_category = 'SHORT_TOUR' THEN p_transport_mode ELSE NULL END,
                CASE WHEN p_req_category = 'SHORT_TOUR' THEN NVL(p_is_expense_claim, 'N') ELSE 'N' END,
                CASE WHEN p_req_category = 'SHORT_TOUR' THEN NVL(p_estimated_expense, 0) ELSE 0 END,
                'D', 'D', 'DRAFT',
                SYSDATE, p_actor_id, p_comments
            )
            RETURNING id INTO p_id;
        ELSE
            -- UPDATE EXISTING DRAFT (Only applicant's own Draft status)
            UPDATE HRMS.short_leave_tour_req
               SET req_no             = CASE
                                            WHEN p_req_category = 'SHORT_LEAVE' THEN 'SL-'
                                            ELSE 'ST-'
                                        END || TO_CHAR(TRUNC(p_req_date), 'YYYYMM') || '-' || LPAD(p_id, 4, '0'),
                   req_category       = p_req_category,
                   purpose_type       = p_purpose_type,
                   sl_mode            = l_sl_mode,
                   req_date           = TRUNC(p_req_date),
                   out_time           = p_out_time,
                   in_time            = p_in_time,
                   duration_minutes   = l_minutes,
                   duration_display   = l_display,
                   reason_purpose     = p_reason,
                   destination_place  = CASE WHEN p_req_category = 'SHORT_TOUR' THEN p_destination ELSE NULL END,
                   contact_during_abs = p_contact,
                   transport_mode     = CASE WHEN p_req_category = 'SHORT_TOUR' THEN p_transport_mode ELSE NULL END,
                   is_expense_claim   = CASE WHEN p_req_category = 'SHORT_TOUR' THEN NVL(p_is_expense_claim, 'N') ELSE 'N' END,
                   estimated_expense  = CASE WHEN p_req_category = 'SHORT_TOUR' THEN NVL(p_estimated_expense, 0) ELSE 0 END,
                   comments           = p_comments,
                   upd_date           = SYSDATE,
                   upd_by             = p_actor_id
             WHERE id             = p_id
               AND empid          = p_empid
               AND (p_company_id IS NULL OR com_id = p_company_id)
               AND status         = 'D'
               AND request_status = 'D';

            IF SQL%ROWCOUNT = 0 THEN
                RAISE_APPLICATION_ERROR(-20856, 'Only your own Draft requests can be edited.');
            END IF;
        END IF;
    END save_draft;

    -- ========================================================================
    -- 2. SUBMIT / FORWARD REQUEST (Follows PKG_LEAVE_APPROVAL Route)
    --    Optional RP -> Alternative Final Approvers (HOD/PLANT_HEAD/MD) -> HRD Record
    -- ========================================================================
    PROCEDURE submit_request
    (
        p_id         IN NUMBER,
        p_company_id IN NUMBER,
        p_actor_id   IN NUMBER
    )
    IS
        l_rec     HRMS.short_leave_tour_req%ROWTYPE;
        l_company NUMBER;
        l_route   t_route;
        l_count   NUMBER;
        l_status  VARCHAR2(50);
    BEGIN
        SAVEPOINT sl_submit_start;
        check_actor(p_actor_id);

        BEGIN
            SELECT *
              INTO l_rec
              FROM HRMS.short_leave_tour_req
             WHERE id = p_id
               FOR UPDATE;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20858, 'Short leave / tour request not found.');
        END;

        SELECT com_id INTO l_company FROM HRMS.employees WHERE id = l_rec.empid;
        IF p_company_id IS NULL OR l_company IS NULL OR l_company <> p_company_id THEN
            RAISE_APPLICATION_ERROR(-20805, 'Request does not belong to the selected company.');
        END IF;
        IF l_rec.empid <> p_actor_id THEN
            RAISE_APPLICATION_ERROR(-20806, 'Only the applicant can submit this request.');
        END IF;
        IF l_rec.status <> 'D' OR l_rec.request_status <> 'D' THEN
            RAISE_APPLICATION_ERROR(-20857, 'Only a Draft request can be submitted.');
        END IF;

        -- Re-verify monthly quota before final submission (all conditions, Short Leave only)
        HRMS.pr_validate_sl_quota(
            p_empid        => l_rec.empid,
            p_req_date     => l_rec.req_date,
            p_req_category => l_rec.req_category,
            p_purpose_type => NULL,
            p_exclude_id   => l_rec.id,
            p_max_allowed  => 3
        );

        SELECT COUNT(*) INTO l_count FROM HRMS.short_leave_app_history WHERE req_id = p_id;
        IF l_count <> 0 THEN
            RAISE_APPLICATION_ERROR(-20808, 'Existing approval history requires review before submission.');
        END IF;

        -- Build leave-matched route: RP (10) -> HOD/PLANT_HEAD/MD (20..40) -> LEAVE_RECORD (50)
        build_route(l_rec.empid, l_company, l_route);

        FOR i IN 1 .. 5 LOOP
            IF l_route(i).employee_id IS NOT NULL THEN
                IF i = 1 OR (i IN (2, 3, 4) AND l_route(1).employee_id IS NULL) THEN
                    l_status := 'PENDING';
                ELSE
                    l_status := 'WAITING';
                END IF;

                INSERT INTO HRMS.short_leave_app_history
                (
                    req_id, step_no, approver_level, approver_id,
                    approval_status, com_id, comments, ent_date, ent_by
                )
                VALUES
                (
                    p_id, l_route(i).step_no, l_route(i).role_code, l_route(i).employee_id,
                    l_status, l_company, 'Assigned: ' || l_route(i).role_code, SYSDATE, p_actor_id
                );
            END IF;
        END LOOP;

        UPDATE HRMS.short_leave_tour_req
           SET status         = 'P',
               request_status = 'F',
               current_stage  = CASE
                                    WHEN l_route(1).employee_id IS NOT NULL THEN 'PENDING_RP'
                                    ELSE 'PENDING_FINAL'
                                END,
               upd_date       = SYSDATE,
               upd_by         = p_actor_id
         WHERE id = p_id;

        check_history(p_id, l_company);
    EXCEPTION WHEN OTHERS THEN
        ROLLBACK TO sl_submit_start;
        RAISE;
    END submit_request;

    -- ========================================================================
    -- 3. TAKE ACTION (APPROVE / REJECT / RECORD) — Follows PKG_LEAVE_APPROVAL
    --    - RP APPROVE: promotes all eligible final candidates (HOD/PLANT_HEAD/MD) to PENDING
    --    - Final APPROVE: cancels competing finals, promotes HRD (LEAVE_RECORD) to PENDING,
    --      sets request Approved ('A'/'A'), and applies attendance coverage
    --    - REJECT: cancels remaining PENDING/WAITING steps (including HRD), sets Rejected ('R')
    --    - RECORD (HRD only, after final approval): marks LEAVE_RECORD as RECORDED
    -- ========================================================================
    PROCEDURE take_action
    (
        p_req_id     IN NUMBER,
        p_company_id IN NUMBER,
        p_actor_id   IN NUMBER,
        p_action     IN VARCHAR2,
        p_comments   IN VARCHAR2 DEFAULT NULL
    )
    IS
        l_rec     HRMS.short_leave_tour_req%ROWTYPE;
        l_step    HRMS.short_leave_app_history%ROWTYPE;
        l_company NUMBER;
        l_action  VARCHAR2(20) := UPPER(TRIM(p_action));
    BEGIN
        SAVEPOINT sl_action_start;
        check_actor(p_actor_id);

        -- Normalize friendly action aliases
        IF l_action = 'APPROVED' THEN
            l_action := 'APPROVE';
        ELSIF l_action = 'REJECTED' THEN
            l_action := 'REJECT';
        ELSIF l_action = 'RECORDED' THEN
            l_action := 'RECORD';
        END IF;

        IF l_action IS NULL OR l_action NOT IN ('APPROVE', 'REJECT', 'RECORD') THEN
            RAISE_APPLICATION_ERROR(-20859, 'Invalid action. Use APPROVE, REJECT, or RECORD.');
        END IF;
        IF LENGTHB(p_comments) > 500 THEN
            RAISE_APPLICATION_ERROR(-20811, 'Comments must fit within 500 bytes.');
        END IF;

        -- Serialize all candidates on parent request so only one decision wins
        SELECT *
          INTO l_rec
          FROM HRMS.short_leave_tour_req
         WHERE id = p_req_id
           FOR UPDATE;

        SELECT com_id INTO l_company FROM HRMS.employees WHERE id = l_rec.empid;
        IF p_company_id IS NULL OR l_company IS NULL OR l_company <> p_company_id THEN
            RAISE_APPLICATION_ERROR(-20805, 'Request does not belong to the selected company.');
        END IF;

        check_history(p_req_id, p_company_id);

        SELECT *
          INTO l_step
          FROM HRMS.short_leave_app_history
         WHERE req_id          = p_req_id
           AND com_id          = p_company_id
           AND approver_id     = p_actor_id
           AND approval_status = 'PENDING'
           FOR UPDATE;

        IF l_action = 'RECORD' THEN
            IF l_step.approver_level <> 'LEAVE_RECORD'
               OR NVL(l_rec.status, '#') <> 'A'
               OR NVL(l_rec.request_status, '#') <> 'A' THEN
                RAISE_APPLICATION_ERROR(-20813, 'HRD can record only after a final HOD, Plant Head, or MD approval.');
            END IF;
        ELSE
            IF l_step.approver_level = 'LEAVE_RECORD'
               OR NVL(l_rec.status, '#') <> 'P'
               OR NVL(l_rec.request_status, '#') <> 'F'
               OR l_rec.empid = p_actor_id THEN
                RAISE_APPLICATION_ERROR(-20814, 'This request is not available for your approval.');
            END IF;
        END IF;

        UPDATE HRMS.short_leave_app_history
           SET approval_status = CASE l_action
                                     WHEN 'APPROVE' THEN 'APPROVED'
                                     WHEN 'REJECT'  THEN 'REJECTED'
                                     ELSE 'RECORDED'
                                 END,
               approval_date   = SYSDATE,
               comments        = p_comments,
               upd_date        = SYSDATE,
               upd_by          = p_actor_id
         WHERE id              = l_step.id
           AND approval_status = 'PENDING';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(-20815, 'Approval history is inconsistent; no action was saved.');
        END IF;

        IF l_action = 'REJECT' THEN
            UPDATE HRMS.short_leave_app_history
               SET approval_status = 'CANCELLED',
                   upd_date        = SYSDATE,
                   upd_by          = p_actor_id
             WHERE req_id          = p_req_id
               AND approval_status IN ('PENDING', 'WAITING');

        ELSIF l_action = 'APPROVE' AND l_step.approver_level = 'RP' THEN
            UPDATE HRMS.short_leave_app_history
               SET approval_status = 'PENDING',
                   upd_date        = SYSDATE,
                   upd_by          = p_actor_id
             WHERE req_id          = p_req_id
               AND approval_status = 'WAITING'
               AND approver_level  IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR');

            IF SQL%ROWCOUNT < 1 THEN
                RAISE_APPLICATION_ERROR(-20816, 'An eligible final approver is required after RP recommendation.');
            END IF;

        ELSIF l_action = 'APPROVE' THEN
            -- Final approver wins: cancel other competing final approvers and activate HRD recording
            UPDATE HRMS.short_leave_app_history
               SET approval_status = 'CANCELLED',
                   upd_date        = SYSDATE,
                   upd_by          = p_actor_id
             WHERE req_id          = p_req_id
               AND approval_status = 'PENDING'
               AND approver_level  IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR');

            UPDATE HRMS.short_leave_app_history
               SET approval_status = 'PENDING',
                   upd_date        = SYSDATE,
                   upd_by          = p_actor_id
             WHERE req_id          = p_req_id
               AND approver_level  = 'LEAVE_RECORD'
               AND approval_status = 'WAITING';

            IF SQL%ROWCOUNT <> 1 THEN
                RAISE_APPLICATION_ERROR(-20816, 'Exactly one HRD recording step is required.');
            END IF;
        END IF;

        UPDATE HRMS.short_leave_tour_req
           SET status         = CASE
                                    WHEN l_action = 'REJECT' THEN 'R'
                                    WHEN l_action = 'RECORD' OR l_step.approver_level <> 'RP' THEN 'A'
                                    ELSE 'P'
                                END,
               request_status = CASE
                                    WHEN l_action = 'REJECT' THEN 'R'
                                    WHEN l_action = 'RECORD' OR l_step.approver_level <> 'RP' THEN 'A'
                                    ELSE 'F'
                                END,
               current_stage  = CASE
                                    WHEN l_action = 'REJECT' THEN 'REJECTED'
                                    WHEN l_action = 'RECORD' THEN 'RECORDED'
                                    WHEN l_step.approver_level = 'RP' THEN 'PENDING_FINAL'
                                    ELSE 'PENDING_HRD_RECORD'
                                END,
               upd_date       = SYSDATE,
               upd_by         = p_actor_id
         WHERE id = p_req_id;

        check_history(p_req_id, l_company);

        -- On final approval, immediately apply late-in / early-out coverage on ATTENDANCE_DETAILS
        IF l_action = 'APPROVE'
           AND l_step.approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
        THEN
            apply_attendance_coverage(p_req_id);
        END IF;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO sl_action_start;
            RAISE_APPLICATION_ERROR(-20860, 'No pending action is assigned to you for this request and company.');
        WHEN TOO_MANY_ROWS THEN
            ROLLBACK TO sl_action_start;
            RAISE_APPLICATION_ERROR(-20818, 'Duplicate pending assignments for one actor require administrator review.');
        WHEN OTHERS THEN
            ROLLBACK TO sl_action_start;
            RAISE;
    END take_action;

    -- ========================================================================
    -- 3b. PROCESS APPROVAL BY HISTORY_ID (Backward-compatible APEX wrapper)
    -- ========================================================================
    PROCEDURE process_approval
    (
        p_history_id IN NUMBER,
        p_action     IN VARCHAR2,
        p_actor_id   IN NUMBER,
        p_comments   IN VARCHAR2 DEFAULT NULL
    )
    IS
        l_req_id NUMBER;
        l_com_id NUMBER;
    BEGIN
        SELECT req_id, com_id
          INTO l_req_id, l_com_id
          FROM HRMS.short_leave_app_history
         WHERE id              = p_history_id
           AND approver_id     = p_actor_id
           AND approval_status = 'PENDING';

        take_action(
            p_req_id     => l_req_id,
            p_company_id => l_com_id,
            p_actor_id   => p_actor_id,
            p_action     => p_action,
            p_comments   => p_comments
        );
    EXCEPTION WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20860, 'Pending approval or HRD record task not found or already processed.');
    END process_approval;

    -- ========================================================================
    -- 4. CANCEL REQUEST
    -- ========================================================================
    PROCEDURE cancel_request
    (
        p_id       IN NUMBER,
        p_actor_id IN NUMBER,
        p_reason   IN VARCHAR2
    )
    IS
    BEGIN
        UPDATE HRMS.short_leave_tour_req
           SET status         = 'C',
               request_status = 'C',
               current_stage  = 'CANCELLED',
               comments       = SUBSTR(NVL(comments, '') || ' [Cancelled: ' || p_reason || ']', 1, 500),
               upd_date       = SYSDATE,
               upd_by         = p_actor_id
         WHERE id     = p_id
           AND empid  = p_actor_id
           AND status IN ('D', 'P');

        IF SQL%ROWCOUNT = 0 THEN
            RAISE_APPLICATION_ERROR(-20861, 'Only your own Draft or Pending requests can be cancelled.');
        END IF;

        UPDATE HRMS.short_leave_app_history
           SET approval_status = 'CANCELLED',
               upd_date        = SYSDATE,
               upd_by          = p_actor_id
         WHERE req_id          = p_id
           AND approval_status IN ('PENDING', 'WAITING');
    END cancel_request;

    -- ========================================================================
    -- 5. DELETE DRAFT
    -- ========================================================================
    PROCEDURE delete_draft
    (
        p_id       IN NUMBER,
        p_actor_id IN NUMBER
    )
    IS
    BEGIN
        DELETE FROM HRMS.short_leave_tour_req
         WHERE id             = p_id
           AND empid          = p_actor_id
           AND status         = 'D'
           AND request_status = 'D';

        IF SQL%ROWCOUNT = 0 THEN
            RAISE_APPLICATION_ERROR(-20862, 'Only your own Draft applications can be deleted.');
        END IF;
    END delete_draft;

    -- ========================================================================
    -- 6. GET DEFAULT SLOT TIMES FROM ATTENDANCE_DETAILS
    --    IN_TIME (p_from_time) = Start Time, OUT_TIME (p_to_time) = End Time
    --    For LATE_IN:   IN_TIME = Office Start Time -> OUT_TIME = Actual Punch In-Time
    --    For MID_DAY:   IN_TIME = Mid-Day Leave Start -> OUT_TIME = Return from Short Leave
    --    For EARLY_OUT: IN_TIME = Actual Punch Out-Time -> OUT_TIME = Office End Time
    -- ========================================================================
    PROCEDURE get_default_slot_times
    (
        p_empid      IN  NUMBER,
        p_req_date   IN  DATE,
        p_sl_mode    IN  VARCHAR2,
        p_from_time  OUT VARCHAR2,
        p_to_time    OUT VARCHAR2
    )
    IS
        l_shift_start DATE;
        l_shift_end   DATE;
        l_actual_in   DATE;
        l_actual_out  DATE;
    BEGIN
        p_from_time := NULL;
        p_to_time   := NULL;

        IF p_empid IS NULL OR p_req_date IS NULL THEN
            RETURN;
        END IF;

        BEGIN
            SELECT NVL(regular_in_time, shift_start_time),
                   NVL(regular_out_time, shift_end_time),
                   in_time,
                   out_time
              INTO l_shift_start, l_shift_end, l_actual_in, l_actual_out
              FROM HRMS.attendance_details
             WHERE emp_id = p_empid
               AND attendance_date >= TRUNC(p_req_date)
               AND attendance_date < TRUNC(p_req_date) + 1
               AND ROWNUM = 1;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RETURN;
        END;

        IF UPPER(TRIM(p_sl_mode)) = 'LATE_IN' THEN
            -- Covers late arrival: Start (IN_TIME) = Office Start, End (OUT_TIME) = Actual Punch In
            IF l_shift_start IS NOT NULL THEN
                p_from_time := TO_CHAR(l_shift_start, 'HH12:MI AM');
            END IF;
            IF l_actual_in IS NOT NULL AND (l_shift_start IS NULL OR l_actual_in > l_shift_start) THEN
                p_to_time := TO_CHAR(l_actual_in, 'HH12:MI AM');
            END IF;
        ELSIF UPPER(TRIM(p_sl_mode)) = 'EARLY_OUT' THEN
            -- Covers early exit: Start (IN_TIME) = Actual Punch Out, End (OUT_TIME) = Office End
            IF l_actual_out IS NOT NULL AND (l_shift_end IS NULL OR l_actual_out < l_shift_end) THEN
                p_from_time := TO_CHAR(l_actual_out, 'HH12:MI AM');
            END IF;
            IF l_shift_end IS NOT NULL THEN
                p_to_time := TO_CHAR(l_shift_end, 'HH12:MI AM');
            END IF;
        END IF;
    END get_default_slot_times;

    -- ========================================================================
    -- 7. APPLY ATTENDANCE COVERAGE ON FINAL APPROVAL
    --    IN_TIME = Start Time, OUT_TIME = End Time (OUT_TIME > IN_TIME)
    --    - LATE_IN:   covers late gap [shift_start .. actual_in] with [sl.in_time .. sl.out_time]
    --    - EARLY_OUT: covers early-out gap [actual_out .. shift_end] with [sl.in_time .. sl.out_time]
    --    - MID_DAY:   records short leave reference on attendance remarks
    -- ========================================================================
    PROCEDURE apply_attendance_coverage
    (
        p_req_id IN NUMBER
    )
    IS
        l_rec         HRMS.short_leave_tour_req%ROWTYPE;
        l_att         HRMS.attendance_details%ROWTYPE;
        l_shift_start DATE;
        l_shift_end   DATE;
        l_ov_start    DATE;
        l_ov_end      DATE;
        l_covered     NUMBER := 0;
        l_curr_mins   NUMBER := 0;
        l_new_mins    NUMBER := 0;
        l_tag         VARCHAR2(80);
        l_new_remarks VARCHAR2(255);
    BEGIN
        SELECT *
          INTO l_rec
          FROM HRMS.short_leave_tour_req
         WHERE id     = p_req_id
           AND status = 'A';

        IF l_rec.in_time IS NULL OR l_rec.out_time IS NULL OR l_rec.out_time <= l_rec.in_time THEN
            RETURN;
        END IF;

        BEGIN
            SELECT *
              INTO l_att
              FROM HRMS.attendance_details
             WHERE emp_id = l_rec.empid
               AND (l_rec.com_id IS NULL OR com_id = l_rec.com_id)
               AND attendance_date >= TRUNC(l_rec.req_date)
               AND attendance_date < TRUNC(l_rec.req_date) + 1
               AND ROWNUM = 1
               FOR UPDATE;
        EXCEPTION WHEN NO_DATA_FOUND THEN
            -- Attendance row not generated yet; leave approval intact
            RETURN;
        END;

        l_shift_start := NVL(l_att.regular_in_time, l_att.shift_start_time);
        l_shift_end   := NVL(l_att.regular_out_time, l_att.shift_end_time);
        l_tag         := NVL(l_rec.req_no, 'SL#' || l_rec.id);

        IF l_att.remarks IS NULL THEN
            l_new_remarks := 'Short Leave ' || l_tag || ' (' || TO_CHAR(l_rec.in_time, 'HH12:MI AM') || '-' || TO_CHAR(l_rec.out_time, 'HH12:MI AM') || ')';
        ELSIF INSTR(l_att.remarks, l_tag) > 0 THEN
            l_new_remarks := l_att.remarks;
        ELSE
            l_new_remarks := SUBSTR(l_att.remarks || '; SL ' || l_tag, 1, 255);
        END IF;

        IF UPPER(TRIM(l_rec.sl_mode)) = 'LATE_IN'
           AND l_shift_start IS NOT NULL
           AND l_att.in_time IS NOT NULL
           AND l_att.in_time > l_shift_start
        THEN
            -- Overlap between late window [shift_start, actual_in] and short leave [in_time, out_time]
            l_ov_start  := GREATEST(l_shift_start, l_rec.in_time);
            l_ov_end    := LEAST(l_att.in_time, l_rec.out_time);
            l_covered   := GREATEST(0, ROUND((l_ov_end - l_ov_start) * 1440));
            l_curr_mins := GREATEST(0, ROUND((l_att.in_time - l_shift_start) * 1440));
            l_new_mins  := GREATEST(0, l_curr_mins - l_covered);

            UPDATE HRMS.attendance_details
               SET late_in = TO_CHAR(l_new_mins),
                   remarks = l_new_remarks
             WHERE attendance_id = l_att.attendance_id;

        ELSIF UPPER(TRIM(l_rec.sl_mode)) = 'EARLY_OUT'
              AND l_shift_end IS NOT NULL
              AND l_att.out_time IS NOT NULL
              AND l_att.out_time < l_shift_end
        THEN
            -- Overlap between early-out window [actual_out, shift_end] and short leave [in_time, out_time]
            l_ov_start  := GREATEST(l_att.out_time, l_rec.in_time);
            l_ov_end    := LEAST(l_shift_end, l_rec.out_time);
            l_covered   := GREATEST(0, ROUND((l_ov_end - l_ov_start) * 1440));
            l_curr_mins := GREATEST(0, ROUND((l_shift_end - l_att.out_time) * 1440));
            l_new_mins  := GREATEST(0, l_curr_mins - l_covered);

            UPDATE HRMS.attendance_details
               SET early_out = TO_CHAR(l_new_mins),
                   remarks   = l_new_remarks
             WHERE attendance_id = l_att.attendance_id;
        ELSE
            UPDATE HRMS.attendance_details
               SET remarks = l_new_remarks
             WHERE attendance_id = l_att.attendance_id;
        END IF;
    EXCEPTION WHEN NO_DATA_FOUND THEN
        RETURN;
    END apply_attendance_coverage;

    -- ========================================================================
    -- 8. SERVER-SIDE FORM VALIDATION FOR APEX PAGE 486
    --    Kept in DB package so APEX Validation PL/SQL stays well under APEX's
    --    2,000 / 4,000 character validation field limit.
    -- ========================================================================
    FUNCTION validate_request
    (
        p_id                IN VARCHAR2,
        p_company_id        IN NUMBER,
        p_empid             IN NUMBER,
        p_req_category      IN VARCHAR2,
        p_req_date          IN VARCHAR2,
        p_in_time           IN VARCHAR2,
        p_out_time          IN VARCHAR2,
        p_reason            IN VARCHAR2,
        p_estimated_expense IN VARCHAR2 DEFAULT NULL
    ) RETURN VARCHAR2
    IS
        l_id           NUMBER;
        l_used         NUMBER;
        l_draft_cnt    NUMBER;
        l_date         DATE;
        l_out_time     DATE;
        l_in_time      DATE;
        l_expense      NUMBER;
        l_month_name   VARCHAR2(50);
        l_req_category VARCHAR2(20) := UPPER(NVL(TRIM(p_req_category), 'SHORT_LEAVE'));

        FUNCTION parse_date(p_dt_str VARCHAR2) RETURN DATE IS
            l_raw VARCHAR2(100) := TRIM(p_dt_str);
        BEGIN
            IF l_raw IS NULL THEN RETURN NULL; END IF;
            BEGIN RETURN TRUNC(TO_DATE(l_raw, 'YYYY-MM-DD'));  EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-YYYY')); EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-RRRR')); EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD/MM/YYYY'));  EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MM-YYYY'));  EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TRUNC(TO_DATE(l_raw));                EXCEPTION WHEN OTHERS THEN NULL; END;
            RETURN NULL;
        END;

        FUNCTION parse_time(p_dt DATE, p_time_str VARCHAR2) RETURN DATE IS
            l_dt_str   VARCHAR2(20)  := TO_CHAR(TRUNC(p_dt), 'YYYY-MM-DD');
            l_raw      VARCHAR2(100) := TRIM(p_time_str);
            l_combined VARCHAR2(130);
            l_parsed   DATE;
        BEGIN
            IF p_dt IS NULL OR l_raw IS NULL THEN RETURN NULL; END IF;

            l_combined := l_dt_str || ' ' || l_raw;
            BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH12:MI AM');    EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH12:MI:SS AM'); EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH24:MI');       EXCEPTION WHEN OTHERS THEN NULL; END;
            BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH24:MI:SS');    EXCEPTION WHEN OTHERS THEN NULL; END;

            -- Handle full date-time strings and re-anchor time-of-day onto TRUNC(p_dt)
            BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH12:MI AM');    EXCEPTION WHEN OTHERS THEN NULL; END;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH12:MI:SS AM'); EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH24:MI');       EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH24:MI:SS');    EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-YYYY HH12:MI AM');   EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-YYYY HH12:MI:SS AM');EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-YYYY HH24:MI');      EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-RRRR HH12:MI AM');   EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
            IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-RRRR HH24:MI');      EXCEPTION WHEN OTHERS THEN NULL; END; END IF;

            IF l_parsed IS NOT NULL THEN
                RETURN TRUNC(p_dt) + (l_parsed - TRUNC(l_parsed));
            END IF;

            RETURN NULL;
        END;
    BEGIN
        -- 1. If editing an existing record, confirm it belongs to the user and is still Draft
        IF TRIM(p_id) IS NOT NULL THEN
            BEGIN
                l_id := TO_NUMBER(TRIM(p_id));
            EXCEPTION WHEN OTHERS THEN
                RETURN 'অবৈধ আবেদন আইডি (Invalid Request ID)।';
            END;

            SELECT COUNT(*)
              INTO l_draft_cnt
              FROM HRMS.short_leave_tour_req r
             WHERE r.id = l_id
               AND r.empid = p_empid
               AND (p_company_id IS NULL OR r.com_id = p_company_id)
               AND r.status = 'D'
               AND r.request_status = 'D';

            IF l_draft_cnt = 0 THEN
                RETURN 'শুধুমাত্র নিজের ড্রাফট (Draft) আবেদন এডিট করা যাবে। জমা দেওয়া বা অনুমোদিত আবেদন পরিবর্তন করা যাবে না।';
            END IF;
        END IF;

        -- 2. Date validation
        IF TRIM(p_req_date) IS NULL THEN
            RETURN 'আবেদনের তারিখ প্রদান করুন।';
        END IF;

        l_date := parse_date(p_req_date);
        IF l_date IS NULL THEN
            RETURN 'তারিখের ফরম্যাট সঠিক নয় (সঠিক ফরম্যাট: YYYY-MM-DD)।';
        END IF;

        -- 3. Policy Check: 3-per-month quota strictly applies to SHORT_LEAVE only
        IF l_req_category = 'SHORT_LEAVE' THEN
            l_used := HRMS.fn_get_monthly_sl_count(
                p_empid        => p_empid,
                p_req_date     => l_date,
                p_req_category => 'SHORT_LEAVE',
                p_purpose_type => NULL,
                p_exclude_id   => l_id
            );

            IF l_used >= 3 THEN
                l_month_name := TO_CHAR(l_date, 'FMMonth YYYY');
                RETURN 'মাসিক কোটা অতিক্রম করেছে! প্রতি মাসে সর্বোচ্চ ৩টি শর্ট লিভ অনুমোদিত। ' ||
                       l_month_name || ' মাসে আপনি ইতোমধ্যে ' || l_used || 'টি শর্ট লিভ নিয়েছেন/আবেদন করেছেন।';
            END IF;
        END IF;

        -- 4. Time format & sequence check (IN_TIME = Start Time, OUT_TIME = End Time)
        IF TRIM(p_in_time) IS NULL OR TRIM(p_out_time) IS NULL THEN
            RETURN 'শুরুর সময় (In Time / Start Time) এবং শেষ সময় (Out Time / End Time) উভয়ই প্রদান করুন।';
        END IF;

        l_in_time  := parse_time(l_date, p_in_time);
        l_out_time := parse_time(l_date, p_out_time);

        IF l_in_time IS NULL OR l_out_time IS NULL THEN
            RETURN 'সময়ের ফরম্যাট সঠিক নয়। উদাহরণ: 08:00 AM এবং 10:30 AM (অথবা 24-hour ফরম্যাট 08:00, 10:30)।';
        END IF;

        IF l_out_time <= l_in_time THEN
            RETURN 'শেষ সময় (Out Time / End Time) অবশ্যই শুরুর সময় (In Time / Start Time) থেকে বেশি হতে হবে।';
        END IF;

        -- 5. Reason required check
        IF TRIM(p_reason) IS NULL THEN
            RETURN 'কারণ / বিবরণ (Reason) অবশ্যই প্রদান করুন।';
        END IF;

        -- 6. Estimated expense numeric check (supports comma-formatted values like 1,500.00)
        IF l_req_category = 'SHORT_TOUR' AND TRIM(p_estimated_expense) IS NOT NULL THEN
            BEGIN
                l_expense := TO_NUMBER(REPLACE(TRIM(p_estimated_expense), ',', ''));
                IF l_expense < 0 THEN
                    RETURN 'আনুমানিক খরচ ঋণাত্মক হতে পারবে না।';
                END IF;
            EXCEPTION WHEN OTHERS THEN
                RETURN 'আনুমানিক খরচের মান সঠিক সংখ্যা নয়।';
            END;
        END IF;

        RETURN NULL;
    END validate_request;

END pkg_short_leave_approval;
/
