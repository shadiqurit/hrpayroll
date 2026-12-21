-- ============================================================================
-- Oracle APEX Page 1003 - AJAX Callback Processes
-- Create these 2 processes under Page 1003 -> Processing -> Ajax Callback
-- ============================================================================

--------------------------------------------------------------------------------
-- AJAX Callback 1: Name = SAVE_REPORT
-- Purpose: Creates or updates a report in REPORTS (including all parameters &
--          quick User Group permissions) from the JSON payload in G_CLOB_01.
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_save_report(
        p_actor_id => TO_NUMBER(:USER_ID)
    );
END;
/

--------------------------------------------------------------------------------
-- AJAX Callback 2: Name = DELETE_REPORT
-- Purpose: Deletes the report currently being edited and returns Page 1001 URL.
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_delete_report(
        p_actor_id => TO_NUMBER(:USER_ID)
    );
END;
/
