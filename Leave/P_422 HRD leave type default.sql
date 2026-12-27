SELECT TO_CHAR(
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
           )
       ) AS current_leave_type_id
  FROM HRMS.leave_request lr
  JOIN HRMS.employees e ON e.id = lr.empid
  LEFT JOIN HRMS.leave_consumption lc ON lc.leave_id = lr.leave_id
 WHERE lr.leave_id = :P422_LEAVE_ID
   AND e.com_id = :G_COM_ID
