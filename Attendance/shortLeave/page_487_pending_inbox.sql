-- ============================================================================
-- Page 487: Short Leave & Tour Approval & HRD Record Register (Pending Inbox)
-- Region Type: Interactive Report
-- Source: SQL Query
-- Link Column: REQ_NO -> Target URL = #ACTION_URL# (hide ACTION_URL, HISTORY_ID, REQ_ID)
-- Opens Page 488 with P488_ID = REQ_ID and P488_DID = HISTORY_ID
-- Includes:
--   1. Pending approvals for RP / HOD / Plant Head / Managing Director (ACTION_TYPE = 'APPROVAL')
--   2. Pending HRD recordings after final approval for LEAVE_RECORD user (ACTION_TYPE = 'HRD_RECORD')
-- ============================================================================
SELECT 
    h.history_id,
    h.req_id,
    h.req_no,
    h.empcode || ' - ' || h.emp_name                   AS employee,
    h.department_name,
    h.designation_name,
    h.req_category_desc                                AS category,
    h.purpose_type_desc                                AS purpose_type,
    h.sl_mode_desc                                     AS leave_slot,
    h.req_date_char                                    AS leave_date,
    h.in_time_char || ' - ' || h.out_time_char         AS timings,
    h.duration_display                                 AS duration,
    h.reason_purpose                                   AS reason,
    h.destination_place                                AS destination,
    CASE
        WHEN h.req_category = 'SHORT_LEAVE' THEN h.monthly_sl_used || ' / 3'
        ELSE 'Exempt (Tour)'
    END                                                AS monthly_quota,
    h.approver_level_text                              AS my_step,
    CASE h.action_type
        WHEN 'HRD_RECORD' THEN 'HRD Record (রেকর্ড)'
        ELSE 'Approval (অনুমোদন)'
    END                                                AS action_required,
    h.current_step_text                                AS current_step,
    h.approved_by_text                                 AS approved_by,
    h.applied_date,
    APEX_PAGE.GET_URL(
        p_page        => '488',
        p_clear_cache => '488',
        p_items       => 'P488_ID,P488_DID',
        p_values      => h.req_id || ',' || h.history_id
    )                                                  AS action_url
  FROM HRMS.v_short_leave_pending_inbox h
 WHERE h.approver_id = :USER_ID
   AND (:G_COM_ID IS NULL OR h.com_id = :G_COM_ID)
 ORDER BY CASE WHEN h.action_type = 'APPROVAL' THEN 1 ELSE 2 END,
          h.applied_date DESC,
          h.req_id DESC;
