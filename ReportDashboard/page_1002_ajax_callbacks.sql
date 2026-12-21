-- ============================================================================
-- Oracle APEX Page 1002 - AJAX Callback Processes (8 Processes)
-- Create these under Page 1002 -> Processing -> Ajax Callback
-- ============================================================================

-- 1. Name: LOAD_GROUP_PERMS
BEGIN
    pkg_report_dashboard.ajax_get_group_perms(p_actor_id => TO_NUMBER(:USER_ID));
END;
/

-- 2. Name: SAVE_GROUP_PERMS
BEGIN
    pkg_report_dashboard.ajax_save_group_perms(p_actor_id => TO_NUMBER(:USER_ID));
END;
/

-- 3. Name: COPY_GROUP_PERMS
BEGIN
    pkg_report_dashboard.ajax_copy_group_perms(p_actor_id => TO_NUMBER(:USER_ID));
END;
/

-- 4. Name: SAVE_EMP_PERM
BEGIN
    pkg_report_dashboard.ajax_save_emp_perm(p_actor_id => TO_NUMBER(:USER_ID));
END;
/

-- 5. Name: DELETE_EMP_PERM
BEGIN
    pkg_report_dashboard.ajax_delete_emp_perm(p_actor_id => TO_NUMBER(:USER_ID));
END;
/

-- 6. Name: SAVE_DASH_ACCESS
BEGIN
    pkg_report_dashboard.ajax_save_dash_access(p_actor_id => TO_NUMBER(:USER_ID));
END;
/

-- 7. Name: DELETE_DASH_ACCESS
BEGIN
    pkg_report_dashboard.ajax_delete_dash_access(p_actor_id => TO_NUMBER(:USER_ID));
END;
/

-- 8. Name: SIMULATE_USER
BEGIN
    pkg_report_dashboard.ajax_simulate_user(p_actor_id => TO_NUMBER(:USER_ID));
END;
/
