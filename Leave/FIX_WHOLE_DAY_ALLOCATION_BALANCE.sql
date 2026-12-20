-- ============================================================================
-- Fix existing fractional SL/CL/RL allocations and LEAVE_REQUEST balance
-- snapshots after installing the whole-day FN_LEAVE_ENTITLEMENT / deduction
-- update.
--
-- Run as HRMS in SQL*Plus / SQLcl AFTER deploying:
--   @@FN_LEAVE_ENTITLEMENT.sql
--   @@PKG_LEAVE_APPROVAL.sql
--   @@POST_LEAVE_CONSUMPTION.sql
--   @@PKG_LEAVE_FOR_LATE.sql
--
-- Does NOT auto-commit. Review the printed counts and COMMIT (or ROLLBACK).
-- EL allocations (2.5 days/month confirmed rule) are intentionally untouched.
-- ============================================================================
SET SERVEROUTPUT ON

DECLARE
    v_alloc_updated NUMBER := 0;
    v_req_updated   NUMBER := 0;
BEGIN
    -- 1. Round any existing fractional SL, CL, RL allocation rows to whole days.
    UPDATE HRMS.leave_allocation la
       SET la.allocated_days = ROUND(la.allocated_days, 0),
           la.upd_date       = SYSDATE
     WHERE la.allocated_days <> TRUNC(la.allocated_days)
       AND EXISTS (
           SELECT 1
             FROM HRMS.leave_types lt
            WHERE lt.lt_id = la.leave_type_id
              AND UPPER(TRIM(lt.short_code)) IN ('SL', 'CL', 'RL')
       );
    v_alloc_updated := SQL%ROWCOUNT;

    -- 2. Refresh LEAVE_REQUEST.LEAVE_BALANCE snapshots for approved SL/CL/RL
    --    requests using each request's whole-day allocation minus its recorded
    --    point-in-time LEAVE_TAKEN. Uses safe LEAVE_CONSUMPTION link first, then
    --    direct LT_ID / short_code match so unrelated legacy rows cannot abort.
    FOR r IN (
        SELECT lr.leave_id,
               la.allocated_days - NVL(lr.leave_taken, 0) AS new_balance
          FROM HRMS.leave_request lr
          JOIN HRMS.employees e ON e.id = lr.empid
          LEFT JOIN HRMS.leave_consumption lc ON lc.leave_id = lr.leave_id
          JOIN HRMS.leave_types lt
            ON lt.lt_id = COALESCE(
                   lc.leave_type_id,
                   CASE WHEN REGEXP_LIKE(TRIM(lr.leave_type), '^[0-9]+$')
                        THEN TO_NUMBER(TRIM(lr.leave_type)) END
               )
            OR (lc.leave_type_id IS NULL
                AND NOT REGEXP_LIKE(TRIM(lr.leave_type), '^[0-9]+$')
                AND UPPER(TRIM(lt.short_code)) = UPPER(TRIM(lr.leave_type))
                AND lt.active_flag = 'Y'
                AND (lt.com_id = e.com_id
                     OR (lt.com_id IS NULL AND NOT EXISTS (
                         SELECT 1 FROM HRMS.leave_types l2
                          WHERE l2.com_id = e.com_id
                            AND l2.active_flag = 'Y'
                            AND UPPER(TRIM(l2.short_code)) = UPPER(TRIM(lt.short_code))
                     ))))
          JOIN HRMS.leave_allocation la
            ON la.empid = lr.empid
           AND la.leave_type_id = lt.lt_id
           AND la.allocation_year = NVL(lc.consum_year, EXTRACT(YEAR FROM lr.l_start_date))
         WHERE lr.leave_status = 'A'
           AND lr.request_status = 'A'
           AND lr.leave_taken IS NOT NULL
           AND lr.leave_balance <> TRUNC(lr.leave_balance)
           AND UPPER(TRIM(lt.short_code)) IN ('SL', 'CL', 'RL')
    ) LOOP
        UPDATE HRMS.leave_request
           SET leave_balance = r.new_balance
         WHERE leave_id = r.leave_id;
        v_req_updated := v_req_updated + SQL%ROWCOUNT;
    END LOOP;

    DBMS_OUTPUT.PUT_LINE('Updated LEAVE_ALLOCATION rows (SL/CL/RL): ' || v_alloc_updated);
    DBMS_OUTPUT.PUT_LINE('Updated LEAVE_REQUEST balance snapshots:  ' || v_req_updated);
    DBMS_OUTPUT.PUT_LINE('Review the results below, then run COMMIT; or ROLLBACK;');
END;
/

-- Preview check: verify no fractional SL/CL/RL allocations or approved balances remain
SELECT la.allocation_id, la.empid, lt.short_code, la.allocation_year, la.allocated_days
  FROM HRMS.leave_allocation la
  JOIN HRMS.leave_types lt ON lt.lt_id = la.leave_type_id
 WHERE UPPER(TRIM(lt.short_code)) IN ('SL', 'CL', 'RL')
   AND la.allocated_days <> TRUNC(la.allocated_days);

SELECT lr.leave_id, lr.empid, lr.leave_type, lr.leave_balance, lr.leave_taken
  FROM HRMS.leave_request lr
 WHERE lr.leave_status = 'A'
   AND lr.request_status = 'A'
   AND lr.leave_balance <> TRUNC(lr.leave_balance);
