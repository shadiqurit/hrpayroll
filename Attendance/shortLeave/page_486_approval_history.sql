-- ============================================================================
-- Page 486: Approval & HRD Record Step Tracker (Read-Only Classic/IR Region)
-- Region Title: অনুমোদনের ধাপ ও হিস্ট্রি (Approval & HRD Record Steps)
-- Server-side Condition: Item is NOT NULL -> P486_ID
-- Shows every step in the saved route (RP -> HOD / Plant Head / MD -> HRD Record)
-- so the applicant can see exactly who holds the request and at which step.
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
  JOIN HRMS.short_leave_tour_req r ON r.id = s.req_id
 WHERE s.req_id = TO_NUMBER(TRIM(:P486_ID))
   AND r.empid = :USER_ID
   AND (:G_COM_ID IS NULL OR r.com_id = :G_COM_ID)
 ORDER BY s.step_no, s.history_id;
