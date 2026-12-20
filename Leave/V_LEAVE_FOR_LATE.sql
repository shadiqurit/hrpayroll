-- Reporting view for APEX Interactive Report / Grid and Leave Details Report.
CREATE OR REPLACE VIEW HRMS.v_leave_for_late AS
SELECT lfl.lfl_id,
       lfl.empid,
       v.ipi          AS emp_code,
       e.empno        AS emp_old,
       v.fullname     AS employee_name,
       v.department,
       v.designation,
       v.employment,
       lfl.com_id,
       lfl.deduct_month,
       TO_CHAR(
           TO_DATE(TO_CHAR(lfl.deduct_month) || '01', 'YYYYMMDD'),
           'Mon, YYYY',
           'NLS_DATE_LANGUAGE=ENGLISH'
       )              AS month_label,
       lfl.deduct_year,
       lfl.late_count,
       lfl.calc_days,
       lfl.leave_type,
       CASE lfl.leave_type
           WHEN 'CL'  THEN 'Casual'
           WHEN 'EL'  THEN 'Earned'
           WHEN 'LWP' THEN 'LWP'
           ELSE lfl.leave_type
       END            AS leave_type_label,
       lfl.leave_type_id,
       lfl.deduct_days,
       lfl.salary_month,
       CASE
           WHEN lfl.salary_month IS NOT NULL THEN
               TO_CHAR(
                   TO_DATE(TO_CHAR(lfl.salary_month) || '01', 'YYYYMMDD'),
                   'Mon, YYYY',
                   'NLS_DATE_LANGUAGE=ENGLISH'
               )
       END            AS salary_month_label,
       lfl.lwp_amount,
       lfl.lwp_posted_yn,
       lfl.msa_id,
       lfl.is_adjusted,
       lfl.status,
       lfl.remarks,
       lfl.ent_by,
       lfl.ent_date,
       lfl.upd_by,
       lfl.upd_date
  FROM HRMS.leave_for_late lfl
  LEFT JOIN HRMS.employees e
    ON e.id = lfl.empid
  LEFT JOIN HRMS.v_emp v
    ON v.emp_id = lfl.empid;
