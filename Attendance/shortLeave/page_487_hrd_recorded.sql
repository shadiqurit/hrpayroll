-- ============================================================================
-- Page 487: HRD Recorded Short Leave & Tour Register (Completed HRD Records)
-- Region Type: Interactive Report
-- Source: SQL Query
-- Link Column: REQ_NO -> Target URL = #ACTION_URL# (opens Page 488 read-only)
-- ============================================================================
SELECT
    r.history_id,
    r.req_id,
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
    r.approved_by_text                                 AS approved_by,
    r.recorded_by,
    r.recorded_date_char                               AS recorded_date,
    r.hrd_comments                                     AS remarks,
    APEX_PAGE.GET_URL(
        p_page        => '488',
        p_clear_cache => '488',
        p_items       => 'P488_ID,P488_DID',
        p_values      => r.req_id || ',' || r.history_id
    )                                                  AS action_url
  FROM HRMS.v_short_leave_hrd_recorded r
 WHERE r.hrd_empid = :USER_ID
   AND (:G_COM_ID IS NULL OR r.com_id = :G_COM_ID)
 ORDER BY r.recorded_date DESC, r.req_id DESC;
