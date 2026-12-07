-- ============================================================================
-- Page 485: Monthly Quota Summary Badge / Card (Dynamic by P485_TARGET_DATE)
-- Region Type: Cards or Classic Report
-- Page Items to Submit: P485_TARGET_DATE
-- Policy: Max 3 Short Leaves per month (all conditions, Short Leave only)
-- ============================================================================
WITH sel AS (
    SELECT CASE
               WHEN TRIM(:P485_TARGET_DATE) IS NULL THEN TRUNC(SYSDATE)
               WHEN REGEXP_LIKE(TRIM(:P485_TARGET_DATE), '^\d{4}-\d{2}-\d{2}$')
                    THEN TO_DATE(TRIM(:P485_TARGET_DATE), 'YYYY-MM-DD')
               ELSE TO_DATE(TRIM(:P485_TARGET_DATE), 'DD-MON-YYYY')
           END AS target_dt
      FROM DUAL
)
SELECT 
    TO_CHAR(sel.target_dt, 'FMMonth YYYY')                                                         AS selected_month,
    3                                                                                              AS max_allowed_quota,
    HRMS.fn_get_monthly_sl_count(:USER_ID, sel.target_dt, 'SHORT_LEAVE', NULL)                     AS used_quota,
    GREATEST(0, 3 - HRMS.fn_get_monthly_sl_count(:USER_ID, sel.target_dt, 'SHORT_LEAVE', NULL))    AS remaining_quota
  FROM sel;
