-- ============================================================================
-- Package: HRMS.PKG_LEAVE_FOR_LATE
-- Monthly late-attendance leave deduction engine (every 3 lates = 1 day)
-- Waterfall priority: CL (Casual Leave) -> EL (Earned Leave) -> LWP (Salary)
--
-- Caller / APEX Page Process owns COMMIT (each procedure uses SAVEPOINT).
-- ============================================================================
CREATE OR REPLACE PACKAGE HRMS.pkg_leave_for_late AUTHID DEFINER AS

    -- Generate monthly late-attendance deductions for YYYYMM (e.g., 202611, 202612).
    -- Idempotent: re-running replaces unadjusted auto rows for the month while
    -- preserving HR-adjusted/cancelled rows (unless p_overwrite_adjusted = 1)
    -- and always preserving rows already posted to salary (LWP_POSTED_YN = 'Y').
    PROCEDURE generate_month (
        p_deduct_month       IN NUMBER,
        p_com_id             IN NUMBER DEFAULT NULL,
        p_empid              IN NUMBER DEFAULT NULL,
        p_actor_id           IN NUMBER DEFAULT NULL,
        p_overwrite_adjusted IN NUMBER DEFAULT 0
    );

    -- Manually adjust a LEAVE_FOR_LATE row (change leave type CL/EL/LWP, days,
    -- target LWP salary month, or remarks). Passing p_deduct_days = 0 cancels it.
    PROCEDURE adjust_record (
        p_lfl_id       IN NUMBER,
        p_leave_type   IN VARCHAR2,
        p_deduct_days  IN NUMBER,
        p_salary_month IN NUMBER DEFAULT NULL,
        p_remarks      IN VARCHAR2 DEFAULT NULL,
        p_actor_id     IN NUMBER DEFAULT NULL
    );

    -- Waive / cancel a LEAVE_FOR_LATE row without deleting its audit trail.
    PROCEDURE cancel_record (
        p_lfl_id   IN NUMBER,
        p_remarks  IN VARCHAR2 DEFAULT NULL,
        p_actor_id IN NUMBER DEFAULT NULL
    );

    -- Post unposted LWP late deductions for a payroll month into
    -- HRMS.MONTHLY_SALARY_ADJUSTMENT (HEAD_TYPE = 'DEDUCTION').
    PROCEDURE post_lwp_to_salary (
        p_salary_month IN NUMBER,
        p_com_id       IN NUMBER   DEFAULT NULL,
        p_empid        IN NUMBER   DEFAULT NULL,
        p_actor_id     IN NUMBER   DEFAULT NULL,
        p_headcode     IN VARCHAR2 DEFAULT 'LWP',
        p_head_name    IN VARCHAR2 DEFAULT 'Late Attendance LWP Deduction'
    );

END pkg_leave_for_late;
/

CREATE OR REPLACE PACKAGE BODY HRMS.pkg_leave_for_late AS

    PROCEDURE validate_yyyymm (p_month IN NUMBER, p_label IN VARCHAR2) IS
    BEGIN
        IF p_month IS NULL
           OR p_month <> TRUNC(p_month)
           OR p_month < 200001
           OR p_month > 209912
           OR MOD(p_month, 100) NOT BETWEEN 1 AND 12 THEN
            RAISE_APPLICATION_ERROR(-20851,
                p_label || ' must be a valid YYYYMM integer (e.g., 202611).');
        END IF;
    END validate_yyyymm;

    FUNCTION resolve_leave_type_id (
        p_short_code IN VARCHAR2,
        p_com_id     IN NUMBER
    ) RETURN NUMBER IS
        l_lt_id NUMBER;
    BEGIN
        SELECT lt.lt_id
          INTO l_lt_id
          FROM HRMS.leave_types lt
         WHERE UPPER(TRIM(lt.short_code)) = UPPER(TRIM(p_short_code))
           AND lt.active_flag = 'Y'
           AND (lt.com_id = p_com_id
                OR (lt.com_id IS NULL AND NOT EXISTS (
                    SELECT 1
                      FROM HRMS.leave_types local_lt
                     WHERE UPPER(TRIM(local_lt.short_code)) = UPPER(TRIM(p_short_code))
                       AND local_lt.active_flag = 'Y'
                       AND local_lt.com_id = p_com_id
                )))
           AND ROWNUM = 1;
        RETURN l_lt_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN NULL;
    END resolve_leave_type_id;

    PROCEDURE generate_month (
        p_deduct_month       IN NUMBER,
        p_com_id             IN NUMBER DEFAULT NULL,
        p_empid              IN NUMBER DEFAULT NULL,
        p_actor_id           IN NUMBER DEFAULT NULL,
        p_overwrite_adjusted IN NUMBER DEFAULT 0
    ) IS
        l_month_start DATE;
        l_month_end   DATE;
        l_year        NUMBER;
        l_overwrite   NUMBER := NVL(p_overwrite_adjusted, 0);
    BEGIN
        SAVEPOINT lfl_gen_start;

        validate_yyyymm(p_deduct_month, 'Deduction month');
        IF l_overwrite NOT IN (0, 1) THEN
            RAISE_APPLICATION_ERROR(-20852, 'p_overwrite_adjusted must be 0 or 1.');
        END IF;

        l_month_start := TO_DATE(TO_CHAR(p_deduct_month) || '01', 'YYYYMMDD');
        l_month_end   := LAST_DAY(l_month_start);
        l_year        := TRUNC(p_deduct_month / 100);

        -- --------------------------------------------------------------------
        -- Step 1: Single set-based DELETE of old unadjusted/unposted rows for
        --         all eligible employees in scope (100% idempotent re-runs and
        --         clears stale rows when attendance was later corrected).
        -- --------------------------------------------------------------------
        DELETE FROM HRMS.leave_for_late t
         WHERE t.deduct_month = p_deduct_month
           AND t.lwp_posted_yn = 'N'
           AND EXISTS (
               SELECT 1
                 FROM HRMS.employees e
                WHERE e.id = t.empid
                  AND ((p_empid IS NOT NULL AND e.id = p_empid)
                       OR (p_empid IS NULL AND e.status = 1
                           AND (p_com_id IS NULL OR e.com_id = p_com_id)))
           )
           AND NOT EXISTS (
               SELECT 1
                 FROM HRMS.leave_for_late p
                WHERE p.empid = t.empid
                  AND p.deduct_month = p_deduct_month
                  AND p.lwp_posted_yn = 'Y'
           )
           AND (
               l_overwrite = 1
               OR NOT EXISTS (
                   SELECT 1
                     FROM HRMS.leave_for_late a
                    WHERE a.empid = t.empid
                      AND a.deduct_month = p_deduct_month
                      AND (a.is_adjusted = 'Y' OR a.status IN ('ADJUSTED', 'CANCELLED'))
               )
           );

        -- --------------------------------------------------------------------
        -- Step 2: Single set-based INSERT computing:
        --   - ONE scan of ATTENDANCE_DETAILS for the selected month
        --   - CL & EL balances ONLY for employees with >= 3 late days
        --   - Waterfall split: CL -> EL -> LWP
        -- --------------------------------------------------------------------
        INSERT INTO HRMS.leave_for_late (
            empid, com_id, deduct_month, deduct_year,
            late_count, calc_days, leave_type, leave_type_id,
            deduct_days, salary_month, is_adjusted, status,
            remarks, ent_by, ent_date
        )
        WITH eligible_emps AS (
            SELECT e.id AS empid,
                   e.com_id
              FROM HRMS.employees e
             WHERE ((p_empid IS NOT NULL AND e.id = p_empid)
                    OR (p_empid IS NULL AND e.status = 1
                        AND (p_com_id IS NULL OR e.com_id = p_com_id)))
               AND NOT EXISTS (
                   SELECT 1
                     FROM HRMS.leave_for_late p
                    WHERE p.empid = e.id
                      AND p.deduct_month = p_deduct_month
                      AND p.lwp_posted_yn = 'Y'
               )
               AND (
                   l_overwrite = 1
                   OR NOT EXISTS (
                       SELECT 1
                         FROM HRMS.leave_for_late a
                        WHERE a.empid = e.id
                          AND a.deduct_month = p_deduct_month
                          AND (a.is_adjusted = 'Y' OR a.status IN ('ADJUSTED', 'CANCELLED'))
                   )
               )
        ),
        late_emps AS (
            SELECT /*+ MATERIALIZE */
                   e.empid,
                   e.com_id,
                   COUNT(DISTINCT TRUNC(ad.attendance_date)) AS late_count,
                   FLOOR(COUNT(DISTINCT TRUNC(ad.attendance_date)) / 3) AS calc_days
              FROM HRMS.attendance_details ad
              JOIN eligible_emps e
                ON e.empid = ad.emp_id
             WHERE ad.attendance_date >= l_month_start
               AND ad.attendance_date < l_month_end + 1
               AND UPPER(TRIM(ad.status)) = 'P'
               AND NVL(ad.weekend, 0) = 0
               AND NVL(ad.holiday, 0) = 0
               AND NVL(TRIM(ad.remarks), '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
               AND ad.late_in IS NOT NULL
               AND TRIM(ad.late_in) <> '0'
               AND CASE
                       WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+(\.[0-9]+)?$')
                       THEN TO_NUMBER(TRIM(ad.late_in))
                       WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+:[0-9]{1,2}$')
                       THEN TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '^[0-9]+')) * 60
                          + TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '[0-9]+$'))
                       ELSE 0
                   END > 0
             GROUP BY e.empid, e.com_id
            HAVING FLOOR(COUNT(DISTINCT TRUNC(ad.attendance_date)) / 3) > 0
        ),
        eff_leave_types AS (
            SELECT com_id, short_code, lt_id
              FROM (
                  SELECT c.com_id,
                         UPPER(TRIM(lt.short_code)) AS short_code,
                         lt.lt_id,
                         ROW_NUMBER() OVER (
                             PARTITION BY c.com_id, UPPER(TRIM(lt.short_code))
                             ORDER BY CASE WHEN lt.com_id = c.com_id THEN 0 ELSE 1 END, lt.lt_id
                         ) AS rn
                    FROM (SELECT DISTINCT com_id FROM late_emps) c
                    JOIN HRMS.leave_types lt
                      ON lt.active_flag = 'Y'
                     AND UPPER(TRIM(lt.short_code)) IN ('CL', 'EL', 'LWP')
                     AND (lt.com_id = c.com_id OR lt.com_id IS NULL)
              )
             WHERE rn = 1
        ),
        cl_bal AS (
            SELECT t.empid,
                   SUM(t.delta_days) AS cl_avail_raw
              FROM (
                  SELECT la.empid, la.allocated_days AS delta_days
                    FROM HRMS.leave_allocation la
                    JOIN HRMS.leave_types lt ON lt.lt_id = la.leave_type_id
                    JOIN late_emps le ON le.empid = la.empid
                   WHERE la.allocation_year = l_year
                     AND UPPER(TRIM(lt.short_code)) = 'CL'
                  UNION ALL
                  SELECT lc.empid, -lc.consumed_days AS delta_days
                    FROM HRMS.leave_consumption lc
                    JOIN HRMS.leave_types lt ON lt.lt_id = lc.leave_type_id
                    JOIN late_emps le ON le.empid = lc.empid
                   WHERE lc.consum_year = l_year
                     AND UPPER(TRIM(lt.short_code)) = 'CL'
                  UNION ALL
                  SELECT lfl.empid, -lfl.deduct_days AS delta_days
                    FROM HRMS.leave_for_late lfl
                    JOIN late_emps le ON le.empid = lfl.empid
                   WHERE lfl.deduct_year = l_year
                     AND lfl.leave_type = 'CL'
                     AND lfl.status <> 'CANCELLED'
              ) t
             GROUP BY t.empid
        ),
        el_alloc_years AS (
            SELECT la.empid,
                   la.allocation_year AS leave_year,
                   SUM(la.allocated_days) AS earned_days,
                   MAX(la.allocated_date) AS as_of_date
              FROM HRMS.leave_allocation la
              JOIN HRMS.leave_types lt ON lt.lt_id = la.leave_type_id
              JOIN late_emps le ON le.empid = la.empid
             WHERE UPPER(TRIM(lt.short_code)) = 'EL'
               AND la.allocation_year <= l_year
               AND la.allocation_year <= EXTRACT(YEAR FROM la.allocated_date)
             GROUP BY la.empid, la.allocation_year
        ),
        el_bal AS (
            SELECT t.empid,
                   SUM(t.delta_days) AS el_avail_raw
              FROM (
                  SELECT a.empid, a.earned_days AS delta_days
                    FROM el_alloc_years a
                  UNION ALL
                  SELECT l.empid, l.adjustment_days AS delta_days
                    FROM HRMS.hr_el_legacy_event l
                    JOIN el_alloc_years a
                      ON a.empid = l.empid AND a.leave_year = l.event_year
                   WHERE l.active_flag = 'Y'
                     AND l.event_kind = 'OPENING'
                     AND l.event_date <= TRUNC(a.as_of_date)
                  UNION ALL
                  SELECT l.empid, -l.source_days AS delta_days
                    FROM HRMS.hr_el_legacy_event l
                    JOIN late_emps le ON le.empid = l.empid
                   WHERE l.active_flag = 'Y'
                     AND l.event_kind IN ('LEAVE', 'ENCASHMENT')
                     AND l.event_year <= l_year
                  UNION ALL
                  SELECT lc.empid, -lc.consumed_days AS delta_days
                    FROM HRMS.leave_consumption lc
                    JOIN HRMS.leave_types lt ON lt.lt_id = lc.leave_type_id
                    JOIN late_emps le ON le.empid = lc.empid
                   WHERE UPPER(TRIM(lt.short_code)) IN ('EL', 'EC')
                     AND NVL(lc.consum_year, EXTRACT(YEAR FROM NVL(lc.start_date, lc.consumption_date))) <= l_year
                  UNION ALL
                  SELECT lfl.empid, -lfl.deduct_days AS delta_days
                    FROM HRMS.leave_for_late lfl
                    JOIN late_emps le ON le.empid = lfl.empid
                   WHERE lfl.deduct_year <= l_year
                     AND lfl.leave_type = 'EL'
                     AND lfl.status <> 'CANCELLED'
              ) t
             GROUP BY t.empid
        ),
        step1_cl AS (
            SELECT le.empid,
                   le.com_id,
                   le.late_count,
                   le.calc_days,
                   LEAST(le.calc_days, GREATEST(0, ROUND(NVL(cb.cl_avail_raw, 0), 2))) AS cl_take,
                   GREATEST(0, ROUND(NVL(eb.el_avail_raw, 0), 2)) AS el_avail
              FROM late_emps le
              LEFT JOIN cl_bal cb ON cb.empid = le.empid
              LEFT JOIN el_bal eb ON eb.empid = le.empid
        ),
        waterfall AS (
            SELECT s.empid,
                   s.com_id,
                   s.late_count,
                   s.calc_days,
                   s.cl_take,
                   LEAST(ROUND(s.calc_days - s.cl_take, 2), s.el_avail) AS el_take,
                   ROUND(
                       ROUND(s.calc_days - s.cl_take, 2)
                       - LEAST(ROUND(s.calc_days - s.cl_take, 2), s.el_avail),
                       2
                   ) AS lwp_take
              FROM step1_cl s
        )
        SELECT w.empid,
               w.com_id,
               p_deduct_month,
               l_year,
               w.late_count,
               w.calc_days,
               'CL',
               cl_lt.lt_id,
               w.cl_take,
               CAST(NULL AS NUMBER(6)),
               'N',
               'POSTED',
               'Auto-generated (' || w.late_count || ' late days in ' || p_deduct_month || ')',
               p_actor_id,
               SYSDATE
          FROM waterfall w
          LEFT JOIN eff_leave_types cl_lt
            ON NVL(cl_lt.com_id, -1) = NVL(w.com_id, -1)
           AND cl_lt.short_code = 'CL'
         WHERE w.cl_take > 0
        UNION ALL
        SELECT w.empid,
               w.com_id,
               p_deduct_month,
               l_year,
               w.late_count,
               w.calc_days,
               'EL',
               el_lt.lt_id,
               w.el_take,
               CAST(NULL AS NUMBER(6)),
               'N',
               'POSTED',
               'Auto-generated: CL exhausted (' || w.late_count || ' late days in ' || p_deduct_month || ')',
               p_actor_id,
               SYSDATE
          FROM waterfall w
          LEFT JOIN eff_leave_types el_lt
            ON NVL(el_lt.com_id, -1) = NVL(w.com_id, -1)
           AND el_lt.short_code = 'EL'
         WHERE w.el_take > 0
        UNION ALL
        SELECT w.empid,
               w.com_id,
               p_deduct_month,
               l_year,
               w.late_count,
               w.calc_days,
               'LWP',
               lwp_lt.lt_id,
               w.lwp_take,
               p_deduct_month,
               'N',
               'POSTED',
               'Auto-generated: CL & EL exhausted, LWP salary deduction (' || w.late_count || ' late days in ' || p_deduct_month || ')',
               p_actor_id,
               SYSDATE
          FROM waterfall w
          LEFT JOIN eff_leave_types lwp_lt
            ON NVL(lwp_lt.com_id, -1) = NVL(w.com_id, -1)
           AND lwp_lt.short_code = 'LWP'
         WHERE w.lwp_take > 0;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO lfl_gen_start;
            RAISE;
    END generate_month;

    PROCEDURE adjust_record (
        p_lfl_id       IN NUMBER,
        p_leave_type   IN VARCHAR2,
        p_deduct_days  IN NUMBER,
        p_salary_month IN NUMBER DEFAULT NULL,
        p_remarks      IN VARCHAR2 DEFAULT NULL,
        p_actor_id     IN NUMBER DEFAULT NULL
    ) IS
        l_rec          HRMS.leave_for_late%ROWTYPE;
        l_target_type  VARCHAR2(10) := UPPER(TRIM(p_leave_type));
        l_target_lt_id NUMBER;
        l_sal_month    NUMBER(6);
        l_existing_id NUMBER;
        l_existing_st VARCHAR2(15);
        l_existing_dy NUMBER;
    BEGIN
        SAVEPOINT lfl_adj_start;

        IF l_target_type IS NULL OR l_target_type NOT IN ('CL', 'EL', 'LWP') THEN
            RAISE_APPLICATION_ERROR(-20853, 'Leave type must be CL, EL, or LWP.');
        END IF;
        IF p_deduct_days IS NULL OR p_deduct_days < 0 THEN
            RAISE_APPLICATION_ERROR(-20854, 'Deduct days must be zero or positive.');
        END IF;

        BEGIN
            SELECT *
              INTO l_rec
              FROM HRMS.leave_for_late
             WHERE lfl_id = p_lfl_id
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20855, 'LEAVE_FOR_LATE record ' || p_lfl_id || ' not found.');
        END;

        IF l_rec.lwp_posted_yn = 'Y' THEN
            RAISE_APPLICATION_ERROR(-20856,
                'Cannot adjust a late LWP record already posted to salary adjustment.');
        END IF;

        IF p_deduct_days = 0 THEN
            UPDATE HRMS.leave_for_late
               SET deduct_days = 0,
                   status      = 'CANCELLED',
                   is_adjusted = 'Y',
                   remarks     = NVL(p_remarks, remarks),
                   upd_by      = p_actor_id,
                   upd_date    = SYSDATE
             WHERE lfl_id = p_lfl_id;
            RETURN;
        END IF;

        IF l_target_type = 'LWP' THEN
            l_sal_month := NVL(p_salary_month, NVL(l_rec.salary_month, l_rec.deduct_month));
            validate_yyyymm(l_sal_month, 'Salary month');
        ELSE
            l_sal_month := NULL;
        END IF;

        -- If changing leave_type to a bucket that already exists for this employee & month,
        -- merge into the target row cleanly instead of failing UK_LEAVE_FOR_LATE_EMP_M_TYPE.
        IF l_target_type <> l_rec.leave_type THEN
            BEGIN
                SELECT lfl_id, status, deduct_days
                  INTO l_existing_id, l_existing_st, l_existing_dy
                  FROM HRMS.leave_for_late
                 WHERE empid = l_rec.empid
                   AND deduct_month = l_rec.deduct_month
                   AND leave_type = l_target_type
                   FOR UPDATE;

                IF l_existing_st = 'CANCELLED' THEN
                    UPDATE HRMS.leave_for_late
                       SET deduct_days  = p_deduct_days,
                           salary_month = l_sal_month,
                           is_adjusted  = 'Y',
                           status       = 'ADJUSTED',
                           remarks      = NVL(p_remarks, remarks),
                           upd_by       = p_actor_id,
                           upd_date     = SYSDATE
                     WHERE lfl_id = l_existing_id;
                ELSE
                    UPDATE HRMS.leave_for_late
                       SET deduct_days  = ROUND(l_existing_dy + p_deduct_days, 2),
                           salary_month = NVL(l_sal_month, salary_month),
                           is_adjusted  = 'Y',
                           status       = 'ADJUSTED',
                           remarks      = NVL(p_remarks, remarks),
                           upd_by       = p_actor_id,
                           upd_date     = SYSDATE
                     WHERE lfl_id = l_existing_id;
                END IF;

                DELETE FROM HRMS.leave_for_late WHERE lfl_id = p_lfl_id;
                RETURN;
            EXCEPTION
                WHEN NO_DATA_FOUND THEN
                    NULL;
            END;
        END IF;

        l_target_lt_id := resolve_leave_type_id(l_target_type, l_rec.com_id);

        UPDATE HRMS.leave_for_late
           SET leave_type    = l_target_type,
               leave_type_id = l_target_lt_id,
               deduct_days   = p_deduct_days,
               salary_month  = l_sal_month,
               is_adjusted   = 'Y',
               status        = 'ADJUSTED',
               remarks       = NVL(p_remarks, remarks),
               upd_by        = p_actor_id,
               upd_date      = SYSDATE
         WHERE lfl_id = p_lfl_id;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO lfl_adj_start;
            RAISE;
    END adjust_record;

    PROCEDURE cancel_record (
        p_lfl_id   IN NUMBER,
        p_remarks  IN VARCHAR2 DEFAULT NULL,
        p_actor_id IN NUMBER DEFAULT NULL
    ) IS
        l_posted CHAR(1);
    BEGIN
        SAVEPOINT lfl_cancel_start;

        BEGIN
            SELECT lwp_posted_yn
              INTO l_posted
              FROM HRMS.leave_for_late
             WHERE lfl_id = p_lfl_id
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20855, 'LEAVE_FOR_LATE record ' || p_lfl_id || ' not found.');
        END;

        IF l_posted = 'Y' THEN
            RAISE_APPLICATION_ERROR(-20856,
                'Cannot cancel a late LWP record already posted to salary adjustment.');
        END IF;

        UPDATE HRMS.leave_for_late
           SET status      = 'CANCELLED',
               is_adjusted = 'Y',
               remarks     = NVL(p_remarks, remarks),
               upd_by      = p_actor_id,
               upd_date    = SYSDATE
         WHERE lfl_id = p_lfl_id;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO lfl_cancel_start;
            RAISE;
    END cancel_record;

    PROCEDURE post_lwp_to_salary (
        p_salary_month IN NUMBER,
        p_com_id       IN NUMBER   DEFAULT NULL,
        p_empid        IN NUMBER   DEFAULT NULL,
        p_actor_id     IN NUMBER   DEFAULT NULL,
        p_headcode     IN VARCHAR2 DEFAULT 'LWP',
        p_head_name    IN VARCHAR2 DEFAULT 'Late Attendance LWP Deduction'
    ) IS
        l_days_in_month NUMBER;
        l_closed_cnt    NUMBER;
        l_gross_earning NUMBER;
        l_deduct_amount NUMBER(12,2);
        l_msa_id        NUMBER;
    BEGIN
        SAVEPOINT lfl_lwp_post_start;

        validate_yyyymm(p_salary_month, 'Salary month');
        l_days_in_month := TO_NUMBER(TO_CHAR(LAST_DAY(TO_DATE(TO_CHAR(p_salary_month) || '01', 'YYYYMMDD')), 'DD'));

        FOR r IN (
            SELECT lfl.lfl_id,
                   lfl.empid,
                   lfl.deduct_month,
                   NVL(lfl.salary_month, lfl.deduct_month) AS target_salary_month,
                   lfl.deduct_days,
                   lfl.late_count
              FROM HRMS.leave_for_late lfl
             WHERE lfl.leave_type = 'LWP'
               AND lfl.status <> 'CANCELLED'
               AND lfl.deduct_days > 0
               AND lfl.lwp_posted_yn = 'N'
               AND NVL(lfl.salary_month, lfl.deduct_month) = p_salary_month
               AND (p_com_id IS NULL OR lfl.com_id = p_com_id)
               AND (p_empid IS NULL OR lfl.empid = p_empid)
               FOR UPDATE OF lfl.lwp_posted_yn
        ) LOOP
            -- Prevent posting LWP into an already finalized monthly salary
            SELECT COUNT(*)
              INTO l_closed_cnt
              FROM HRMS.monthly_salary ms
             WHERE ms.employee_id = r.empid
               AND ms.salary_month = p_salary_month
               AND UPPER(TRIM(NVL(ms.status, 'DRAFT'))) <> 'DRAFT';

            IF l_closed_cnt > 0 THEN
                RAISE_APPLICATION_ERROR(-20857,
                    'Monthly salary ' || p_salary_month || ' for employee ' || r.empid
                    || ' is already finalized. Shift SALARY_MONTH to an open payroll month first.');
            END IF;

            -- Gross monthly earning from employee salary structure
            SELECT NVL(SUM(sl.amount), 0)
              INTO l_gross_earning
              FROM HRMS.emp_salary_structure sl
              JOIN HRMS.allowance_head ah
                ON sl.slno = ah.head_id
             WHERE sl.employee_id = r.empid
               AND UPPER(TRIM(ah.head_type)) = 'EARNING';

            l_deduct_amount := ROUND((l_gross_earning / l_days_in_month) * r.deduct_days, 2);

            INSERT INTO HRMS.monthly_salary_adjustment (
                employee_id, salary_month, headcode, head_name, head_type,
                amount, remarks, created_by, created_date
            ) VALUES (
                r.empid,
                p_salary_month,
                NVL(TRIM(p_headcode), 'LWP'),
                NVL(TRIM(p_head_name), 'Late Attendance LWP Deduction'),
                'DEDUCTION',
                l_deduct_amount,
                'Late attendance LWP (' || r.deduct_days || ' day(s) for ' || r.deduct_month
                    || ', ' || r.late_count || ' late days)',
                p_actor_id,
                SYSDATE
            )
            RETURNING msa_id INTO l_msa_id;

            UPDATE HRMS.leave_for_late
               SET salary_month  = p_salary_month,
                   lwp_amount    = l_deduct_amount,
                   lwp_posted_yn = 'Y',
                   msa_id        = l_msa_id,
                   upd_by        = p_actor_id,
                   upd_date      = SYSDATE
             WHERE lfl_id = r.lfl_id;
        END LOOP;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO lfl_lwp_post_start;
            RAISE;
    END post_lwp_to_salary;

END pkg_leave_for_late;
/
