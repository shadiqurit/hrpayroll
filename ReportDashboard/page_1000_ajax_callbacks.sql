-- ============================================================================
-- Oracle APEX Page 1000 - AJAX Callback Processes
-- Create these 3 processes under Page 1000 -> Processing -> Ajax Callback
-- (Execution Point: Ajax Callback)
-- ============================================================================

--------------------------------------------------------------------------------
-- AJAX Callback 1: Name = RUN_REPORT
-- Purpose: Validates permission & required parameters, logs the run into
--          REPORT_RUN_LOG, and returns JSON with previewUrl & fullUrl.
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_build_report_url(
        p_emp_id => TO_NUMBER(:USER_ID),
        p_com_id => CASE WHEN TRIM(:G_COM_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:G_COM_ID)) END
    );
END;


--------------------------------------------------------------------------------
-- AJAX Callback 2: Name = TOGGLE_FAVORITE
-- Purpose: Pins or unpins a report card for the logged-in user.
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_toggle_favorite(
        p_emp_id => TO_NUMBER(:USER_ID)
    );
END;


--------------------------------------------------------------------------------
-- AJAX Callback 3: Name = GET_FILTER_OPTIONS
-- Purpose: Returns cascading Departments & Employees JSON when Location or
--          Department changes inside the Shared Parameter Panel.
--------------------------------------------------------------------------------
BEGIN
    pkg_report_dashboard.ajax_get_filter_options(
        p_com_id => CASE WHEN TRIM(:G_COM_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:G_COM_ID)) END
    );
END;
