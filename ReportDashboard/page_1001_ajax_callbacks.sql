-- ============================================================================
-- Oracle APEX Page 1001 - AJAX Callback Processes
-- Create these 3 processes under Page 1001 -> Processing -> Ajax Callback
-- ============================================================================

--------------------------------------------------------------------------------
-- AJAX Callback 1: Name = TOGGLE_STATUS
-- Purpose: Toggles REPORTS.STATUS between 'A' (Active) and 'I' (Inactive).
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_toggle_report_status(
        p_actor_id => TO_NUMBER(:USER_ID)
    );
END;
/

--------------------------------------------------------------------------------
-- AJAX Callback 2: Name = DUPLICATE_REPORT
-- Purpose: Clones an existing report as an inactive draft and returns Page 1003 editUrl.
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_duplicate_report(
        p_actor_id => TO_NUMBER(:USER_ID)
    );
END;
/

--------------------------------------------------------------------------------
-- AJAX Callback 3: Name = DELETE_REPORT
-- Purpose: Permanently deletes a report and its linked permissions.
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_delete_report(
        p_actor_id => TO_NUMBER(:USER_ID)
    );
END;
/
