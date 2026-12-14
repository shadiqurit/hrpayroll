-- ============================================================================
-- Page 485: Short Leave & Tour Register - My Applications Query
-- Region Type: Interactive Report
-- Source: SQL Query
-- Page Items to Submit: P485_TARGET_DATE
-- Behavior:
--   - When P485_TARGET_DATE is selected, shows requests for that calendar month.
--   - When P485_TARGET_DATE is cleared (NULL), shows all months.
-- ============================================================================
WITH sel AS (
    SELECT CASE
               WHEN TRIM(:P485_TARGET_DATE) IS NULL THEN NULL
               WHEN REGEXP_LIKE(TRIM(:P485_TARGET_DATE), '^\d{4}-\d{2}-\d{2}$')
                    THEN TO_DATE(TRIM(:P485_TARGET_DATE), 'YYYY-MM-DD')
               ELSE TO_DATE(TRIM(:P485_TARGET_DATE), 'DD-MON-YYYY')
           END AS target_dt
      FROM DUAL
)
SELECT 
    r.id,
    r.req_no,
    r.req_category_desc                                AS category,
    r.purpose_type_desc                                AS purpose_type,
    r.sl_mode_desc                                     AS leave_slot,
    r.req_date_char                                    AS leave_date,
    r.in_time_char || ' - ' || r.out_time_char         AS timings,
    r.duration_display                                 AS duration,
    r.reason_purpose                                   AS reason,
    r.destination_place                                AS destination,
    CASE
        WHEN r.req_category = 'SHORT_LEAVE' THEN r.monthly_sl_used || ' / 3'
        ELSE 'Exempt (Tour)'
    END                                                AS monthly_quota,
    r.status_display_text                              AS status,
    r.current_step_text                                AS current_step,
    r.pending_with                                     AS pending_with,
    r.recording_status                                 AS recording_status,
    r.status                                           AS raw_status,
    -- Edit/View Link using APEX_PAGE.GET_URL
    CASE 
        WHEN r.status = 'D' AND r.request_status = 'D' THEN
            APEX_PAGE.GET_URL(
                p_page        => '486',
                p_clear_cache => '486',
                p_items       => 'P486_ID,P486_READONLY',
                p_values      => r.id || ',N'
            )
        ELSE
            APEX_PAGE.GET_URL(
                p_page        => '486',
                p_clear_cache => '486',
                p_items       => 'P486_ID,P486_READONLY',
                p_values      => r.id || ',Y'
            )
    END AS action_url
  FROM HRMS.v_short_leave_my_report r
  CROSS JOIN sel
 WHERE r.empid = :USER_ID
   AND (sel.target_dt IS NULL OR TRUNC(r.req_date, 'MM') = TRUNC(sel.target_dt, 'MM'))
 ORDER BY r.req_date DESC, r.id DESC;
