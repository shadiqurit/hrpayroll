SELECT t.short_code || ' - ' || t.leave_type_name
       || CASE
              WHEN r.leave_id IS NULL THEN ''
              WHEN t.is_paid = 'N' THEN
                  CASE WHEN t.lt_id = r.current_lt_id THEN ' (Current | Unpaid)'
                       ELSE ' (Unpaid)' END
              WHEN la.allocation_id IS NULL THEN
                  CASE WHEN t.lt_id = r.current_lt_id THEN ' (Current | No Allocation)'
                       ELSE ' (No Allocation)' END
              WHEN t.lt_id = r.current_lt_id THEN
                  ' (Current | Bal: ' || NVL(b.balance_days, la.allocated_days)
                  || ' / Alloc: ' || la.allocated_days || ')'
              ELSE
                  ' (Avail: ' || NVL(b.balance_days, la.allocated_days)
                  || ' / Alloc: ' || la.allocated_days || ')'
          END AS display_value,
       TO_CHAR(t.lt_id) AS return_value
  FROM (
      SELECT lt.lt_id,
             UPPER(TRIM(lt.short_code)) AS short_code,
             lt.leave_type_name,
             NVL(UPPER(TRIM(lt.is_paid)), 'Y') AS is_paid
        FROM HRMS.leave_types lt
       WHERE lt.active_flag = 'Y'
         AND UPPER(TRIM(NVL(lt.short_code, '#'))) <> 'EC'
         AND (lt.com_id = :G_COM_ID
              OR (lt.com_id IS NULL AND NOT EXISTS (
                  SELECT 1
                    FROM HRMS.leave_types local_lt
                   WHERE local_lt.com_id = :G_COM_ID
                     AND local_lt.active_flag = 'Y'
                     AND UPPER(TRIM(local_lt.short_code)) = UPPER(TRIM(lt.short_code)))))
  ) t
  LEFT JOIN (
      SELECT lr.leave_id,
             lr.empid,
             e.com_id,
             EXTRACT(YEAR FROM lr.l_start_date) AS leave_year,
             COALESCE(
                 lc.leave_type_id,
                 CASE WHEN REGEXP_LIKE(TRIM(lr.leave_type), '^[0-9]+$')
                      THEN TO_NUMBER(TRIM(lr.leave_type)) END,
                 (SELECT MAX(lt2.lt_id) KEEP (
                             DENSE_RANK FIRST ORDER BY
                                 CASE WHEN lt2.com_id = e.com_id THEN 0 ELSE 1 END,
                                 CASE WHEN lt2.active_flag = 'Y' THEN 0 ELSE 1 END,
                                 lt2.lt_id
                         )
                    FROM HRMS.leave_types lt2
                   WHERE UPPER(TRIM(lt2.short_code)) = UPPER(TRIM(lr.leave_type))
                     AND (lt2.com_id = e.com_id OR lt2.com_id IS NULL))
             ) AS current_lt_id
        FROM HRMS.leave_request lr
        JOIN HRMS.employees e ON e.id = lr.empid
        LEFT JOIN HRMS.leave_consumption lc ON lc.leave_id = lr.leave_id
       WHERE lr.leave_id = :P422_LEAVE_ID
         AND e.com_id = :G_COM_ID
  ) r ON 1 = 1
  LEFT JOIN HRMS.leave_allocation la
         ON la.empid = r.empid
        AND la.leave_type_id = t.lt_id
        AND la.allocation_year = r.leave_year
  LEFT JOIN HRMS.v_leave_year_balance b
         ON b.empid = r.empid
        AND b.leave_type_id = t.lt_id
        AND b.leave_year = r.leave_year
 ORDER BY CASE t.short_code
              WHEN 'CL' THEN 1
              WHEN 'SL' THEN 2
              WHEN 'EL' THEN 3
              WHEN 'RL' THEN 4
              WHEN 'LWP' THEN 8
              ELSE 5
          END,
          t.leave_type_name
