-- ============================================================================
-- Page 488: Read-Only Request Details Region
-- Region Type: Classic Report (or Cards / Display Region)
-- Source: SQL Query
-- Shows full Short Leave / Short Tour details for P488_ID to an authorized
-- approver or HRD recorder in the applicant's company.
-- ============================================================================
SELECT
    r.id,
    r.req_no,
    r.empcode || ' - ' || r.emp_name                   AS employee,
    r.department_name,
    r.designation_name,
    r.req_category_desc                                AS category,
    r.purpose_type_desc                                AS purpose_type,
    r.sl_mode_desc                                     AS leave_slot,
    r.req_date_char                                    AS leave_date,
    r.in_time_char || ' - ' || r.out_time_char         AS timings,
    r.duration_display                                 AS duration,
    r.reason_purpose                                   AS reason,
    r.destination_place                                AS destination,
    r.transport_mode,
    r.contact_during_abs                               AS contact_no,
    CASE
        WHEN r.req_category = 'SHORT_LEAVE' THEN r.monthly_sl_used || ' / 3 used'
        ELSE 'Exempt (Tour)'
    END                                                AS monthly_quota,
    r.current_step_text                                AS current_step,
    r.pending_with,
    r.recording_status,
    r.status_display_text                              AS status
  FROM HRMS.v_short_leave_my_report r
 WHERE r.id = TO_NUMBER(TRIM(:P488_ID))
   AND (:G_COM_ID IS NULL OR r.com_id = :G_COM_ID)
   AND EXISTS (
       SELECT 1
         FROM HRMS.short_leave_app_history h
        WHERE h.req_id = r.id
          AND h.approver_id = :USER_ID
          AND (:G_COM_ID IS NULL OR h.com_id = :G_COM_ID)
   );
