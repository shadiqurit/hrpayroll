-- ============================================================================
-- Page 488: Server-side Condition for P488_APPROVAL_STATUS & SUBMIT_ACTION
-- Condition Type: Rows Returned (SQL Query)
-- Identical to Leave Page 422 approval visibility condition:
-- Shows Approval Action select list & Submit button ONLY when the logged-in
-- user holds a PENDING RP / HOD / Plant Head / MD step on a Pending ('P'/'F') request.
-- ============================================================================
SELECT 1
  FROM HRMS.v_short_leave_pending_inbox h
 WHERE h.req_id          = TO_NUMBER(TRIM(:P488_ID))
   AND (:G_COM_ID IS NULL OR h.com_id = :G_COM_ID)
   AND h.approver_id     = :USER_ID
   AND h.approval_status = 'PENDING'
   AND h.approver_level  IN ('RP', 'HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
   AND h.status          = 'P'
   AND h.request_status  = 'F';
