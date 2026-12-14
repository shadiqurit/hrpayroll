-- ============================================================================
-- Page 488: Server-side Condition for RECORD Button (Record by HRD)
-- Condition Type: Rows Returned (SQL Query)
-- Identical to Leave Page 422 (P_422 HRD record condition.sql):
-- Shows Record by HRD button ONLY when the request is already Final Approved
-- ('A'/'A') and the logged-in user holds the PENDING LEAVE_RECORD step.
-- ============================================================================
SELECT 1
  FROM HRMS.v_short_leave_pending_inbox h
 WHERE h.req_id          = TO_NUMBER(TRIM(:P488_ID))
   AND (:G_COM_ID IS NULL OR h.com_id = :G_COM_ID)
   AND h.approver_id     = :USER_ID
   AND h.approver_level  = 'LEAVE_RECORD'
   AND h.approval_status = 'PENDING'
   AND h.status          = 'A'
   AND h.request_status  = 'A';
