-- ============================================================================
-- SHORT LEAVE & SHORT TOUR MODULE
-- 04_V_SHORT_LEAVE_VIEWS.sql
-- Views for:
--   1. v_short_leave_approval_steps  : Full step-by-step approval & HRD trail
--   2. v_short_leave_my_report       : Applicant report with Pending With, Step & HRD Record status
--   3. v_short_leave_pending_inbox   : Approver (RP/HOD/Plant Head/MD) + HRD Record pending inbox
--   4. v_short_leave_hrd_recorded    : Completed HRD recorded short leaves & tours register
-- ============================================================================

-- 1. Approval & HRD Recording Steps View
CREATE OR REPLACE VIEW HRMS.v_short_leave_approval_steps AS
SELECT
    h.id AS history_id,
    h.req_id,
    NVL(
        h.step_no,
        CASE UPPER(TRIM(h.approver_level))
            WHEN 'RP'                THEN 10
            WHEN 'HOD'               THEN 20
            WHEN 'PLANT_HEAD'        THEN 30
            WHEN 'MANAGING_DIRECTOR' THEN 40
            WHEN 'LEAVE_RECORD'      THEN 50
            ELSE 99
        END
    ) AS step_no,
    h.approver_level,
    CASE UPPER(TRIM(h.approver_level))
        WHEN 'RP'                THEN 'Reporting Person (RP)'
        WHEN 'HOD'               THEN 'Department Head (HOD)'
        WHEN 'PLANT_HEAD'        THEN 'Plant Head'
        WHEN 'MANAGING_DIRECTOR' THEN 'Managing Director'
        WHEN 'LEAVE_RECORD'      THEN 'HRD Record'
        ELSE h.approver_level
    END AS approver_level_text,
    h.approver_id,
    ap.emp_id AS approver_empcode,
    NVL(TRIM(ap.f_name || ' ' || ap.l_name), 'Employee ID ' || TO_CHAR(h.approver_id)) AS approver_name,
    h.approval_status,
    h.approval_date,
    TO_CHAR(h.approval_date, 'DD-Mon-YYYY HH12:MI AM') AS approval_date_char,
    h.comments,
    h.com_id,
    h.ent_date
  FROM HRMS.short_leave_app_history h
  LEFT JOIN HRMS.employees ap ON ap.id = h.approver_id;


-- 2. Applicant Applications Report View (shows Pending With, Current Step & HRD Record status)
CREATE OR REPLACE VIEW HRMS.v_short_leave_my_report AS
WITH pending_approvers AS (
    SELECT s.req_id,
           LISTAGG(s.approver_name || ' (' || s.approver_level_text || ')', ', ')
               WITHIN GROUP (ORDER BY s.step_no, s.history_id) AS pending_approval_with,
           MIN(s.step_no) AS min_pending_step
      FROM HRMS.v_short_leave_approval_steps s
     WHERE s.approval_status = 'PENDING'
       AND s.approver_level IN ('RP', 'HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
     GROUP BY s.req_id
),
hrd_step AS (
    SELECT s.req_id,
           MAX(CASE WHEN s.approval_status = 'RECORDED' THEN 1 ELSE 0 END) AS is_recorded,
           MAX(CASE WHEN s.approval_status = 'PENDING'  THEN 1 ELSE 0 END) AS is_hrd_pending,
           MAX(CASE WHEN s.approval_status = 'PENDING'
                    THEN s.approver_name || ' (HRD Record)' END) AS pending_hrd_with,
           MAX(CASE WHEN s.approval_status = 'RECORDED' THEN s.approver_name END) AS recorded_by_name,
           MAX(CASE WHEN s.approval_status = 'RECORDED' THEN s.approval_date END) AS recorded_date
      FROM HRMS.v_short_leave_approval_steps s
     WHERE s.approver_level = 'LEAVE_RECORD'
     GROUP BY s.req_id
),
final_approver AS (
    SELECT s.req_id,
           MAX(s.approver_name || ' (' || s.approver_level_text || ')') AS approved_by_text,
           MAX(s.approval_date) AS approved_date
      FROM HRMS.v_short_leave_approval_steps s
     WHERE s.approver_level IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
       AND s.approval_status = 'APPROVED'
     GROUP BY s.req_id
)
SELECT 
    r.id,
    r.req_no,
    r.empid,
    r.empcode,
    TRIM(e.f_name || ' ' || e.l_name) AS emp_name,
    d.dept_name AS department_name,
    ds.designation AS designation_name,
    r.com_id,
    r.req_category,
    CASE r.req_category
        WHEN 'SHORT_LEAVE' THEN 'Short Leave'
        WHEN 'SHORT_TOUR'  THEN 'Short Tour'
        ELSE r.req_category
    END AS req_category_desc,
    r.purpose_type,
    CASE r.purpose_type
        WHEN 'PERSONAL' THEN 'Personal'
        WHEN 'OFFICIAL' THEN 'Official'
        ELSE r.purpose_type
    END AS purpose_type_desc,
    r.sl_mode,
    CASE r.sl_mode
        WHEN 'LATE_IN'   THEN 'Late Coming (সকালে দেরি)'
        WHEN 'MID_DAY'   THEN 'Mid-Day (অফিস চলাকালীন)'
        WHEN 'EARLY_OUT' THEN 'Early Out (আগে প্রস্থান)'
        ELSE r.sl_mode
    END AS sl_mode_desc,
    r.req_date,
    TO_CHAR(r.req_date, 'DD-Mon-YYYY') AS req_date_char,
    TO_CHAR(r.in_time, 'HH12:MI AM')   AS in_time_char,
    TO_CHAR(r.out_time, 'HH12:MI AM')  AS out_time_char,
    r.duration_minutes,
    r.duration_display,
    r.reason_purpose,
    r.destination_place,
    r.contact_during_abs,
    r.transport_mode,
    r.is_expense_claim,
    r.estimated_expense,
    r.status,
    r.request_status,
    r.current_stage,
    -- Exact employee(s) & role currently holding this request
    CASE
        WHEN r.status = 'P' THEN pa.pending_approval_with
        WHEN r.status = 'A' AND NVL(hs.is_hrd_pending, 0) = 1 THEN hs.pending_hrd_with
        ELSE NULL
    END AS pending_with,
    -- Clear step indicator (which step this request is currently at)
    CASE
        WHEN r.status = 'D' THEN 'Draft'
        WHEN r.status = 'P' AND pa.min_pending_step = 10 THEN 'Step 1: Reporting Person (RP)'
        WHEN r.status = 'P' AND pa.min_pending_step IN (20, 30, 40) THEN 'Step 2: Final Approval (HOD / Plant Head / MD)'
        WHEN r.status = 'P' THEN 'Pending Approval'
        WHEN r.status = 'A' AND NVL(hs.is_recorded, 0) = 1 THEN 'Completed (Recorded by HRD)'
        WHEN r.status = 'A' AND NVL(hs.is_hrd_pending, 0) = 1 THEN 'Step 3: Pending HRD Record'
        WHEN r.status = 'A' THEN 'Approved'
        WHEN r.status = 'R' THEN 'Rejected'
        WHEN r.status = 'C' THEN 'Cancelled'
        ELSE r.current_stage
    END AS current_step_text,
    -- HRD Recording Status
    CASE
        WHEN r.status = 'A' AND NVL(hs.is_recorded, 0) = 1 THEN 'Recorded'
        WHEN r.status = 'A' AND NVL(hs.is_hrd_pending, 0) = 1 THEN 'Pending HRD Record'
        WHEN r.status = 'A' THEN 'Approved (No HRD Step)'
        WHEN r.status IN ('R', 'C') THEN 'Not Required'
        WHEN r.status = 'D' THEN 'Draft'
        ELSE 'Awaiting Approval'
    END AS recording_status,
    fa.approved_by_text,
    fa.approved_date,
    hs.recorded_by_name,
    hs.recorded_date,
    -- Combined Display Status with Current Pending Person & Role
    CASE 
        WHEN r.status = 'D' THEN 'Draft'
        WHEN r.status = 'R' THEN 'Rejected'
        WHEN r.status = 'C' THEN 'Cancelled'
        WHEN r.status = 'P' THEN
            CASE
                WHEN pa.pending_approval_with IS NOT NULL THEN 'Pending with ' || pa.pending_approval_with
                ELSE 'Pending Approval'
            END
        WHEN r.status = 'A' THEN
            CASE
                WHEN NVL(hs.is_recorded, 0) = 1 THEN 'Approved (Recorded by HRD)'
                WHEN NVL(hs.is_hrd_pending, 0) = 1 THEN 'Approved - Pending HRD Record'
                ELSE 'Approved'
            END
        ELSE r.status
    END AS status_display_text,
    -- Live monthly quota count for that month (Short Leave only, all conditions)
    HRMS.fn_get_monthly_sl_count(r.empid, r.req_date, 'SHORT_LEAVE', NULL) AS monthly_sl_used,
    3 AS monthly_sl_quota,
    GREATEST(0, 3 - HRMS.fn_get_monthly_sl_count(r.empid, r.req_date, 'SHORT_LEAVE', NULL)) AS monthly_sl_remaining,
    r.ent_date
  FROM HRMS.short_leave_tour_req r
  JOIN HRMS.employees e ON e.id = r.empid
  LEFT JOIN HRMS.departments d ON d.id = e.dept_id
  LEFT JOIN HRMS.designations ds ON ds.id = e.desig_id
  LEFT JOIN pending_approvers pa ON pa.req_id = r.id
  LEFT JOIN hrd_step hs ON hs.req_id = r.id
  LEFT JOIN final_approver fa ON fa.req_id = r.id;


-- 3. Pending Approver & HRD Record Inbox View
--    Includes:
--      a) RP / HOD / PLANT_HEAD / MANAGING_DIRECTOR pending approvals (status = 'P', request_status = 'F')
--      b) HRD (LEAVE_RECORD) pending recordings after final approval (status = 'A', request_status = 'A')
CREATE OR REPLACE VIEW HRMS.v_short_leave_pending_inbox AS
SELECT 
    s.history_id,
    s.req_id,
    r.req_no,
    r.empid,
    r.empcode,
    r.emp_name,
    r.department_name,
    r.designation_name,
    r.req_category,
    r.req_category_desc,
    r.purpose_type,
    r.purpose_type_desc,
    r.sl_mode,
    r.sl_mode_desc,
    r.req_date,
    r.req_date_char,
    r.in_time_char,
    r.out_time_char,
    r.duration_display,
    r.reason_purpose,
    r.destination_place,
    r.contact_during_abs,
    r.transport_mode,
    r.status,
    r.request_status,
    r.current_step_text,
    r.pending_with,
    r.recording_status,
    r.status_display_text,
    r.approved_by_text,
    s.approver_level,
    s.approver_level_text,
    CASE
        WHEN s.approver_level = 'LEAVE_RECORD' THEN 'HRD_RECORD'
        ELSE 'APPROVAL'
    END AS action_type,
    s.approver_id,
    s.approval_status,
    s.step_no,
    r.com_id,
    r.monthly_sl_used,
    r.monthly_sl_quota,
    r.ent_date AS applied_date
  FROM HRMS.v_short_leave_approval_steps s
  JOIN HRMS.v_short_leave_my_report r ON r.id = s.req_id
 WHERE s.approval_status = 'PENDING'
   AND (
       (s.approver_level IN ('RP', 'HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
        AND r.status = 'P' AND r.request_status = 'F')
       OR
       (s.approver_level = 'LEAVE_RECORD'
        AND r.status = 'A' AND r.request_status = 'A')
   );


-- 4. Completed HRD Recorded Short Leaves & Tours View
CREATE OR REPLACE VIEW HRMS.v_short_leave_hrd_recorded AS
SELECT
    s.history_id,
    s.req_id,
    r.req_no,
    r.empid,
    r.empcode,
    r.emp_name,
    r.department_name,
    r.designation_name,
    r.req_category,
    r.req_category_desc,
    r.purpose_type,
    r.purpose_type_desc,
    r.sl_mode,
    r.sl_mode_desc,
    r.req_date,
    r.req_date_char,
    r.in_time_char,
    r.out_time_char,
    r.duration_display,
    r.reason_purpose,
    r.destination_place,
    r.approved_by_text,
    s.approver_id AS hrd_empid,
    s.approver_name AS recorded_by,
    s.approval_date AS recorded_date,
    s.approval_date_char AS recorded_date_char,
    s.comments AS hrd_comments,
    r.com_id,
    r.monthly_sl_used,
    r.monthly_sl_quota,
    r.ent_date AS applied_date
  FROM HRMS.v_short_leave_approval_steps s
  JOIN HRMS.v_short_leave_my_report r ON r.id = s.req_id
 WHERE s.approver_level  = 'LEAVE_RECORD'
   AND s.approval_status = 'RECORDED'
   AND r.status          = 'A'
   AND r.request_status  = 'A';
