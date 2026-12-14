-- ============================================================================
-- Page 488: Read-Only Approval & HRD Record History Region
-- Region Type: Classic Report
-- Source: SQL Query
-- Shows every step (RP -> HOD / Plant Head / MD -> HRD Record) for P488_ID.
-- ============================================================================
SELECT
    s.step_no,
    s.approver_level_text                              AS approval_step,
    s.approver_name                                    AS approver,
    s.approver_empcode                                 AS approver_code,
    CASE s.approval_status
        WHEN 'PENDING'   THEN 'Pending (অপেক্ষমাণ)'
        WHEN 'WAITING'   THEN 'Waiting (পরবর্তী ধাপ)'
        WHEN 'APPROVED'  THEN 'Approved (অনুমোদিত)'
        WHEN 'REJECTED'  THEN 'Rejected (বাতিল)'
        WHEN 'RECORDED'  THEN 'Recorded by HRD (রেকর্ড সম্পন্ন)'
        WHEN 'CANCELLED' THEN 'Not Required / Closed'
        ELSE s.approval_status
    END                                                AS step_status,
    s.approval_date_char                               AS action_date,
    s.comments
  FROM HRMS.v_short_leave_approval_steps s
 WHERE s.req_id = TO_NUMBER(TRIM(:P488_ID))
   AND (:G_COM_ID IS NULL OR s.com_id = :G_COM_ID)
   AND EXISTS (
       SELECT 1
         FROM HRMS.short_leave_app_history h2
        WHERE h2.req_id = s.req_id
          AND h2.approver_id = :USER_ID
          AND (:G_COM_ID IS NULL OR h2.com_id = :G_COM_ID)
   )
 ORDER BY s.step_no, s.history_id;
