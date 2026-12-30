-- ============================================================================
-- Report Calling Dashboard & Permission System
-- File: 02_pkg_report_dashboard.sql
-- Package: PKG_REPORT_DASHBOARD
-- Purpose:
--   - Central permission engine (Super Admin -> Employee Override -> Group -> Default)
--   - Dashboard visibility guard (Navigation Menu & Page Authorization)
--   - Target report page authorization guard
--   - Dynamic URL & shared parameter mapping engine (APEX_PAGE.GET_URL + External URLs)
--   - AJAX JSON handlers for Page 1000 (Run Report, Favorites, Cascading Filters)
--   - Admin management APIs for Group permissions, Employee overrides, Dashboard access
-- ============================================================================

SET DEFINE OFF
CREATE OR REPLACE PACKAGE PKG_REPORT_DASHBOARD AS

    -- Super Admin group ID in USER_GROUP (1 = 'Super Admin')
    c_super_admin_grp CONSTANT NUMBER := 1;

    ----------------------------------------------------------------------------
    -- 1. Permission & Authorization Functions
    ----------------------------------------------------------------------------

    -- Returns 'Y' if employee is allowed to manage reports & permissions
    -- (Super Admin = 1, IT Officer = 9, Admin = 10)
    FUNCTION is_report_admin(
        p_emp_id IN NUMBER
    ) RETURN VARCHAR2;

    FUNCTION is_report_admin_bool(
        p_emp_id IN NUMBER
    ) RETURN BOOLEAN;

    -- Returns 'Y' / 'N' whether employee can see the Report Dashboard
    FUNCTION can_show_dashboard(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2;

    FUNCTION is_dashboard_allowed(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER DEFAULT NULL
    ) RETURN BOOLEAN;

    -- Explains WHY dashboard is allowed or denied
    FUNCTION get_dashboard_reason(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2;

    -- Returns 'Y' / 'N' whether employee can access a specific REPORT_ID
    FUNCTION can_access_report(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER,
        p_com_id    IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2;

    FUNCTION is_report_allowed(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER,
        p_com_id    IN NUMBER DEFAULT NULL
    ) RETURN BOOLEAN;

    -- Explains WHY a report is allowed or denied
    FUNCTION get_access_reason(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER,
        p_com_id    IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2;

    -- Returns 'Y' / 'N' whether employee can access a registered APEX page number
    -- (Useful as a shared APEX Authorization Scheme on report pages 434..449)
    FUNCTION can_access_page(
        p_emp_id  IN NUMBER,
        p_page_no IN NUMBER,
        p_com_id  IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2;

    FUNCTION is_page_allowed(
        p_emp_id  IN NUMBER,
        p_page_no IN NUMBER,
        p_com_id  IN NUMBER DEFAULT NULL
    ) RETURN BOOLEAN;

    ----------------------------------------------------------------------------
    -- 2. Report URL Builder, Audit Logging & Favorites
    ----------------------------------------------------------------------------

    FUNCTION build_report_url(
        p_emp_id       IN NUMBER,
        p_report_id    IN NUMBER,
        p_com_id       IN NUMBER   DEFAULT NULL,
        p_single_date  IN VARCHAR2 DEFAULT NULL,
        p_from_date    IN VARCHAR2 DEFAULT NULL,
        p_to_date      IN VARCHAR2 DEFAULT NULL,
        p_year_month   IN VARCHAR2 DEFAULT NULL,
        p_year         IN VARCHAR2 DEFAULT NULL,
        p_from_year    IN VARCHAR2 DEFAULT NULL,
        p_to_year      IN VARCHAR2 DEFAULT NULL,
        p_location     IN VARCHAR2 DEFAULT NULL,
        p_department   IN VARCHAR2 DEFAULT NULL,
        p_employee     IN VARCHAR2 DEFAULT NULL,
        p_category     IN VARCHAR2 DEFAULT NULL,
        p_for_preview  IN VARCHAR2 DEFAULT 'N'
    ) RETURN VARCHAR2;

    PROCEDURE log_report_run(
        p_emp_id        IN NUMBER,
        p_com_id        IN NUMBER,
        p_report_id     IN NUMBER,
        p_page_no       IN NUMBER,
        p_param_summary IN VARCHAR2
    );

    FUNCTION toggle_favorite(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER
    ) RETURN VARCHAR2;

    ----------------------------------------------------------------------------
    -- 3. APEX AJAX Callback Handlers (Called from Page 1000)
    ----------------------------------------------------------------------------

    PROCEDURE ajax_build_report_url(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER
    );

    PROCEDURE ajax_toggle_favorite(
        p_emp_id IN NUMBER
    );

    PROCEDURE ajax_get_filter_options(
        p_com_id IN NUMBER
    );

    ----------------------------------------------------------------------------
    -- 4. Admin Management APIs (Called from Page 1002)
    ----------------------------------------------------------------------------

    PROCEDURE set_group_perm(
        p_user_grp_id IN NUMBER,
        p_report_id   IN NUMBER,
        p_com_id      IN NUMBER   DEFAULT NULL,
        p_can_view    IN VARCHAR2 DEFAULT 'Y',
        p_can_export  IN VARCHAR2 DEFAULT 'Y',
        p_remarks     IN VARCHAR2 DEFAULT NULL,
        p_actor_id    IN NUMBER   DEFAULT NULL
    );

    -- Syncs a group's permissions to the colon/comma-separated list of REPORT_IDs
    PROCEDURE bulk_set_group_perms(
        p_user_grp_id    IN NUMBER,
        p_report_ids_str IN VARCHAR2,
        p_com_id         IN NUMBER   DEFAULT NULL,
        p_actor_id       IN NUMBER   DEFAULT NULL
    );

    PROCEDURE copy_group_perms(
        p_from_grp_id IN NUMBER,
        p_to_grp_id   IN NUMBER,
        p_com_id      IN NUMBER DEFAULT NULL,
        p_actor_id    IN NUMBER DEFAULT NULL
    );

    PROCEDURE set_emp_perm(
        p_emp_id      IN NUMBER,
        p_report_id   IN NUMBER,
        p_com_id      IN NUMBER   DEFAULT NULL,
        p_access_mode IN VARCHAR2 DEFAULT 'ALLOW',
        p_can_export  IN VARCHAR2 DEFAULT 'Y',
        p_valid_from  IN DATE     DEFAULT NULL,
        p_valid_to    IN DATE     DEFAULT NULL,
        p_remarks     IN VARCHAR2 DEFAULT NULL,
        p_actor_id    IN NUMBER   DEFAULT NULL
    );

    PROCEDURE remove_emp_perm(
        p_perm_id IN NUMBER
    );

    PROCEDURE set_dashboard_access(
        p_scope_type  IN VARCHAR2,
        p_user_grp_id IN NUMBER   DEFAULT NULL,
        p_emp_id      IN NUMBER   DEFAULT NULL,
        p_com_id      IN NUMBER   DEFAULT NULL,
        p_access_mode IN VARCHAR2 DEFAULT 'ALLOW',
        p_remarks     IN VARCHAR2 DEFAULT NULL,
        p_actor_id    IN NUMBER   DEFAULT NULL
    );

    PROCEDURE remove_dashboard_access(
        p_access_id IN NUMBER
    );

    ----------------------------------------------------------------------------
    -- 5. Report Master CRUD & AJAX Handlers (Called from Pages 1001 & 1003)
    ----------------------------------------------------------------------------

    PROCEDURE ajax_save_report(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_toggle_report_status(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_duplicate_report(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_delete_report(
        p_actor_id IN NUMBER
    );

    ----------------------------------------------------------------------------
    -- 6. Permission Manager AJAX Handlers (Called from Page 1002)
    ----------------------------------------------------------------------------

    PROCEDURE ajax_get_group_perms(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_save_group_perms(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_copy_group_perms(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_save_emp_perm(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_delete_emp_perm(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_save_dash_access(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_delete_dash_access(
        p_actor_id IN NUMBER
    );

    PROCEDURE ajax_simulate_user(
        p_actor_id IN NUMBER
    );

END PKG_REPORT_DASHBOARD;
/

CREATE OR REPLACE PACKAGE BODY PKG_REPORT_DASHBOARD AS

    ----------------------------------------------------------------------------
    -- Internal Helper: Load Employee Group & Active Status
    ----------------------------------------------------------------------------
    PROCEDURE get_emp_context(
        p_emp_id    IN  NUMBER,
        p_user_grp  OUT NUMBER,
        p_emp_com   OUT NUMBER,
        p_is_active OUT VARCHAR2
    ) IS
    BEGIN
        p_user_grp  := NULL;
        p_emp_com   := NULL;
        p_is_active := 'N';

        IF p_emp_id IS NULL THEN
            RETURN;
        END IF;

        SELECT NVL(e.user_grp, 0),
               e.com_id,
               CASE WHEN NVL(e.status, 1) = 1 THEN 'Y' ELSE 'N' END
          INTO p_user_grp, p_emp_com, p_is_active
          FROM employees e
         WHERE e.id = p_emp_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            p_user_grp  := NULL;
            p_emp_com   := NULL;
            p_is_active := 'N';
    END get_emp_context;

    ----------------------------------------------------------------------------
    -- Internal Helper: Clean APEX item value (escape commas/colons if needed)
    ----------------------------------------------------------------------------
    FUNCTION clean_apex_val(p_val IN VARCHAR2) RETURN VARCHAR2 IS
        l_val VARCHAR2(4000) := TRIM(p_val);
    BEGIN
        IF l_val IS NULL THEN
            RETURN NULL;
        END IF;
        IF INSTR(l_val, ',') > 0 OR INSTR(l_val, ':') > 0 THEN
            RETURN '\' || REPLACE(l_val, '\', '') || '\';
        END IF;
        RETURN l_val;
    END clean_apex_val;

    ----------------------------------------------------------------------------
    -- Internal Helper: Append item/value pair for APEX_PAGE.GET_URL
    ----------------------------------------------------------------------------
    PROCEDURE append_item_pair(
        p_items IN OUT NOCOPY VARCHAR2,
        p_vals  IN OUT NOCOPY VARCHAR2,
        p_item  IN VARCHAR2,
        p_val   IN VARCHAR2
    ) IS
        l_item VARCHAR2(100) := UPPER(TRIM(p_item));
        l_val  VARCHAR2(4000) := clean_apex_val(p_val);
    BEGIN
        IF l_item IS NULL OR l_val IS NULL THEN
            RETURN;
        END IF;
        IF p_items IS NOT NULL THEN
            p_items := p_items || ',';
            p_vals  := p_vals  || ',';
        END IF;
        p_items := p_items || l_item;
        p_vals  := p_vals  || l_val;
    END append_item_pair;

    ----------------------------------------------------------------------------
    -- 1. Permission & Authorization Functions
    ----------------------------------------------------------------------------

    FUNCTION is_report_admin(
        p_emp_id IN NUMBER
    ) RETURN VARCHAR2 IS
        l_grp    NUMBER;
        l_com    NUMBER;
        l_active VARCHAR2(1);
    BEGIN
        get_emp_context(p_emp_id, l_grp, l_com, l_active);
        IF l_active = 'Y' AND l_grp IN (1, 9, 10) THEN
            RETURN 'Y';
        END IF;
        RETURN 'N';
    END is_report_admin;

    FUNCTION is_report_admin_bool(
        p_emp_id IN NUMBER
    ) RETURN BOOLEAN IS
    BEGIN
        RETURN is_report_admin(p_emp_id) = 'Y';
    END is_report_admin_bool;

    FUNCTION get_access_reason(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER,
        p_com_id    IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2 IS
        l_grp        NUMBER;
        l_emp_com    NUMBER;
        l_eff_com    NUMBER;
        l_active     VARCHAR2(1);
        l_rep_active VARCHAR2(1);
        l_rep_com    NUMBER;
        l_emp_mode   VARCHAR2(10);
        l_grp_view   VARCHAR2(1);
    BEGIN
        get_emp_context(p_emp_id, l_grp, l_emp_com, l_active);
        IF l_active <> 'Y' THEN
            RETURN 'INACTIVE_EMPLOYEE';
        END IF;

        l_eff_com := NVL(p_com_id, l_emp_com);

        BEGIN
            SELECT CASE
                       WHEN UPPER(TRIM(NVL(r.status, 'A'))) IN ('A', 'Y', '1', 'ACTIVE')
                       THEN 'Y' ELSE 'N'
                   END,
                   r.com_id
              INTO l_rep_active, l_rep_com
              FROM reports r
             WHERE r.report_id = p_report_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RETURN 'REPORT_NOT_FOUND';
        END;

        IF l_rep_active <> 'Y' THEN
            RETURN 'INACTIVE_REPORT';
        END IF;

        IF l_rep_com IS NOT NULL AND l_eff_com IS NOT NULL AND l_rep_com <> l_eff_com THEN
            RETURN 'COMPANY_MISMATCH';
        END IF;

        -- 1. Super Admin always has full access to active reports in scope
        IF l_grp = c_super_admin_grp THEN
            RETURN 'SUPER_ADMIN';
        END IF;

        -- 2. Employee-level override (specific company wins over global NULL)
        BEGIN
            SELECT access_mode
              INTO l_emp_mode
              FROM (
                  SELECT ep.access_mode
                    FROM report_emp_perm ep
                   WHERE ep.emp_id    = p_emp_id
                     AND ep.report_id = p_report_id
                     AND (ep.com_id IS NULL OR l_eff_com IS NULL OR ep.com_id = l_eff_com)
                     AND (ep.valid_from IS NULL OR TRUNC(SYSDATE) >= TRUNC(ep.valid_from))
                     AND (ep.valid_to   IS NULL OR TRUNC(SYSDATE) <= TRUNC(ep.valid_to))
                   ORDER BY CASE WHEN ep.com_id IS NOT NULL THEN 0 ELSE 1 END, ep.perm_id DESC
              )
             WHERE ROWNUM = 1;

            IF l_emp_mode = 'DENY' THEN
                RETURN 'EMPLOYEE_DENY';
            ELSIF l_emp_mode = 'ALLOW' THEN
                RETURN 'EMPLOYEE_ALLOW';
            END IF;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                NULL;
        END;

        -- 3. User Group permission (specific company wins over global NULL)
        BEGIN
            SELECT can_view
              INTO l_grp_view
              FROM (
                  SELECT gp.can_view
                    FROM report_group_perm gp
                   WHERE gp.user_grp_id = l_grp
                     AND gp.report_id   = p_report_id
                     AND (gp.com_id IS NULL OR l_eff_com IS NULL OR gp.com_id = l_eff_com)
                   ORDER BY CASE WHEN gp.com_id IS NOT NULL THEN 0 ELSE 1 END, gp.perm_id DESC
              )
             WHERE ROWNUM = 1;

            IF l_grp_view = 'Y' THEN
                RETURN 'GROUP_ALLOW';
            END IF;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                NULL;
        END;

        RETURN 'NO_PERMISSION';
    END get_access_reason;

    FUNCTION can_access_report(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER,
        p_com_id    IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2 IS
        l_reason VARCHAR2(30);
    BEGIN
        l_reason := get_access_reason(p_emp_id, p_report_id, p_com_id);
        IF l_reason IN ('SUPER_ADMIN', 'EMPLOYEE_ALLOW', 'GROUP_ALLOW') THEN
            RETURN 'Y';
        END IF;
        RETURN 'N';
    END can_access_report;

    FUNCTION is_report_allowed(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER,
        p_com_id    IN NUMBER DEFAULT NULL
    ) RETURN BOOLEAN IS
    BEGIN
        RETURN can_access_report(p_emp_id, p_report_id, p_com_id) = 'Y';
    END is_report_allowed;

    FUNCTION get_dashboard_reason(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2 IS
        l_grp         NUMBER;
        l_emp_com     NUMBER;
        l_eff_com     NUMBER;
        l_active      VARCHAR2(1);
        l_mode        VARCHAR2(10);
        l_rep_cnt     NUMBER := 0;
    BEGIN
        get_emp_context(p_emp_id, l_grp, l_emp_com, l_active);
        IF l_active <> 'Y' THEN
            RETURN 'INACTIVE_EMPLOYEE';
        END IF;

        l_eff_com := NVL(p_com_id, l_emp_com);

        -- 1. Super Admin always sees the dashboard
        IF l_grp = c_super_admin_grp THEN
            RETURN 'SUPER_ADMIN';
        END IF;

        -- 2. Explicit Employee-level dashboard rule (DENY or ALLOW)
        BEGIN
            SELECT access_mode
              INTO l_mode
              FROM (
                  SELECT d.access_mode
                    FROM report_dashboard_access d
                   WHERE d.scope_type = 'EMPLOYEE'
                     AND d.emp_id     = p_emp_id
                     AND (d.com_id IS NULL OR l_eff_com IS NULL OR d.com_id = l_eff_com)
                   ORDER BY CASE WHEN d.com_id IS NOT NULL THEN 0 ELSE 1 END, d.access_id DESC
              )
             WHERE ROWNUM = 1;

            IF l_mode = 'DENY' THEN
                RETURN 'EMPLOYEE_DASHBOARD_DENY';
            ELSE
                RETURN 'EMPLOYEE_DASHBOARD_ALLOW';
            END IF;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                NULL;
        END;

        -- 3. Explicit Group-level dashboard rule (DENY or ALLOW)
        BEGIN
            SELECT access_mode
              INTO l_mode
              FROM (
                  SELECT d.access_mode
                    FROM report_dashboard_access d
                   WHERE d.scope_type  = 'GROUP'
                     AND d.user_grp_id = l_grp
                     AND (d.com_id IS NULL OR l_eff_com IS NULL OR d.com_id = l_eff_com)
                   ORDER BY CASE WHEN d.com_id IS NOT NULL THEN 0 ELSE 1 END, d.access_id DESC
              )
             WHERE ROWNUM = 1;

            IF l_mode = 'DENY' THEN
                RETURN 'GROUP_DASHBOARD_DENY';
            ELSE
                RETURN 'GROUP_DASHBOARD_ALLOW';
            END IF;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                NULL;
        END;

        -- 4. Smart Fallback: Show dashboard automatically if user has >= 1 permitted dashboard report
        SELECT COUNT(*)
          INTO l_rep_cnt
          FROM v_report_catalog rc
         WHERE rc.is_active         = 'Y'
           AND rc.show_in_dashboard = 'Y'
           AND (rc.com_id IS NULL OR l_eff_com IS NULL OR rc.com_id = l_eff_com)
           AND can_access_report(p_emp_id, rc.report_id, l_eff_com) = 'Y';

        IF l_rep_cnt > 0 THEN
            RETURN 'HAS_PERMITTED_REPORTS';
        END IF;

        RETURN 'NO_PERMITTED_REPORTS';
    END get_dashboard_reason;

    FUNCTION can_show_dashboard(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2 IS
        l_reason VARCHAR2(40);
    BEGIN
        l_reason := get_dashboard_reason(p_emp_id, p_com_id);
        IF l_reason IN ('SUPER_ADMIN', 'EMPLOYEE_DASHBOARD_ALLOW', 'GROUP_DASHBOARD_ALLOW', 'HAS_PERMITTED_REPORTS') THEN
            RETURN 'Y';
        END IF;
        RETURN 'N';
    END can_show_dashboard;

    FUNCTION is_dashboard_allowed(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER DEFAULT NULL
    ) RETURN BOOLEAN IS
    BEGIN
        RETURN can_show_dashboard(p_emp_id, p_com_id) = 'Y';
    END is_dashboard_allowed;

    FUNCTION can_access_page(
        p_emp_id  IN NUMBER,
        p_page_no IN NUMBER,
        p_com_id  IN NUMBER DEFAULT NULL
    ) RETURN VARCHAR2 IS
        l_grp       NUMBER;
        l_emp_com   NUMBER;
        l_eff_com   NUMBER;
        l_active    VARCHAR2(1);
        l_reg_cnt   NUMBER := 0;
        l_allow_cnt NUMBER := 0;
    BEGIN
        get_emp_context(p_emp_id, l_grp, l_emp_com, l_active);
        IF l_active <> 'Y' THEN
            RETURN 'N';
        END IF;

        IF l_grp = c_super_admin_grp THEN
            RETURN 'Y';
        END IF;

        l_eff_com := NVL(p_com_id, l_emp_com);

        -- Check if this page is registered in REPORTS
        SELECT COUNT(*)
          INTO l_reg_cnt
          FROM v_report_catalog rc
         WHERE rc.page_no   = p_page_no
           AND rc.is_active = 'Y'
           AND (rc.com_id IS NULL OR l_eff_com IS NULL OR rc.com_id = l_eff_com);

        IF l_reg_cnt = 0 THEN
            -- Page is not registered in REPORTS; deny by default when guarded
            RETURN 'N';
        END IF;

        SELECT COUNT(*)
          INTO l_allow_cnt
          FROM v_report_catalog rc
         WHERE rc.page_no   = p_page_no
           AND rc.is_active = 'Y'
           AND (rc.com_id IS NULL OR l_eff_com IS NULL OR rc.com_id = l_eff_com)
           AND can_access_report(p_emp_id, rc.report_id, l_eff_com) = 'Y';

        RETURN CASE WHEN l_allow_cnt > 0 THEN 'Y' ELSE 'N' END;
    END can_access_page;

    FUNCTION is_page_allowed(
        p_emp_id  IN NUMBER,
        p_page_no IN NUMBER,
        p_com_id  IN NUMBER DEFAULT NULL
    ) RETURN BOOLEAN IS
    BEGIN
        RETURN can_access_page(p_emp_id, p_page_no, p_com_id) = 'Y';
    END is_page_allowed;

    ----------------------------------------------------------------------------
    -- 2. Report URL Builder, Audit Logging & Favorites
    ----------------------------------------------------------------------------

    FUNCTION build_report_url(
        p_emp_id       IN NUMBER,
        p_report_id    IN NUMBER,
        p_com_id       IN NUMBER   DEFAULT NULL,
        p_single_date  IN VARCHAR2 DEFAULT NULL,
        p_from_date    IN VARCHAR2 DEFAULT NULL,
        p_to_date      IN VARCHAR2 DEFAULT NULL,
        p_year_month   IN VARCHAR2 DEFAULT NULL,
        p_year         IN VARCHAR2 DEFAULT NULL,
        p_from_year    IN VARCHAR2 DEFAULT NULL,
        p_to_year      IN VARCHAR2 DEFAULT NULL,
        p_location     IN VARCHAR2 DEFAULT NULL,
        p_department   IN VARCHAR2 DEFAULT NULL,
        p_employee     IN VARCHAR2 DEFAULT NULL,
        p_category     IN VARCHAR2 DEFAULT NULL,
        p_for_preview  IN VARCHAR2 DEFAULT 'N'
    ) RETURN VARCHAR2 IS
        l_rep   v_report_catalog%ROWTYPE;
        l_items VARCHAR2(4000);
        l_vals  VARCHAR2(4000);
        l_url   VARCHAR2(4000);
    BEGIN
        IF can_access_report(p_emp_id, p_report_id, p_com_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'You do not have permission to access this report.');
        END IF;

        SELECT *
          INTO l_rep
          FROM v_report_catalog
         WHERE report_id = p_report_id;

        -- Server-side required parameter validation
        IF l_rep.use_single_date = 'R' AND TRIM(p_single_date) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Date is required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_date_range = 'R' AND (TRIM(p_from_date) IS NULL OR TRIM(p_to_date) IS NULL) THEN
            RAISE_APPLICATION_ERROR(-20400, 'From Date and To Date are required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_year_month = 'R' AND TRIM(p_year_month) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Year Month is required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_year = 'R' AND TRIM(p_year) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Year is required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_year_range = 'R' AND (TRIM(p_from_year) IS NULL OR TRIM(p_to_year) IS NULL) THEN
            RAISE_APPLICATION_ERROR(-20400, 'From Year and To Year are required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_location = 'R' AND TRIM(p_location) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Location is required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_department = 'R' AND TRIM(p_department) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Department is required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_employee = 'R' AND TRIM(p_employee) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Employee is required for "' || l_rep.report_name || '".');
        END IF;
        IF l_rep.use_category = 'R' AND TRIM(p_category) IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Category is required for "' || l_rep.report_name || '".');
        END IF;

        -- Build URL by Target Type
        IF UPPER(l_rep.target_type) = 'APEX_PAGE' THEN
            IF l_rep.page_no IS NULL THEN
                RAISE_APPLICATION_ERROR(-20404, 'Target APEX Page Number is not configured for "' || l_rep.report_name || '".');
            END IF;

            IF l_rep.use_single_date <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_single_date, p_single_date);
            END IF;
            IF l_rep.use_date_range <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_from_date, p_from_date);
                append_item_pair(l_items, l_vals, l_rep.item_to_date,   p_to_date);
            END IF;
            IF l_rep.use_year_month <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_year_month, p_year_month);
            END IF;
            IF l_rep.use_year <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_year, p_year);
            END IF;
            IF l_rep.use_year_range <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_from_year, p_from_year);
                append_item_pair(l_items, l_vals, l_rep.item_to_year,   p_to_year);
            END IF;
            IF l_rep.use_location <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_location, p_location);
            END IF;
            IF l_rep.use_department <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_department, p_department);
            END IF;
            IF l_rep.use_employee <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_employee, p_employee);
            END IF;
            IF l_rep.use_category <> 'N' THEN
                append_item_pair(l_items, l_vals, l_rep.item_category, p_category);
            END IF;

            l_url := APEX_PAGE.GET_URL(
                p_page             => l_rep.page_no,
                p_request          => l_rep.extra_request,
                p_clear_cache      => TO_CHAR(l_rep.page_no),
                p_items            => l_items,
                p_values           => l_vals,
                p_printer_friendly => CASE WHEN p_for_preview = 'Y' THEN 'YES' ELSE NULL END
            );
        ELSE
            -- External URL / JasperReports / BI Publisher template
            IF TRIM(l_rep.report_url) IS NULL THEN
                RAISE_APPLICATION_ERROR(-20404, 'Report URL is not configured for "' || l_rep.report_name || '".');
            END IF;

            l_url := l_rep.report_url;
            l_url := REPLACE(l_url, '{SINGLE_DATE}', UTL_URL.ESCAPE(NVL(TRIM(p_single_date), ''), TRUE));
            l_url := REPLACE(l_url, '{DATE}',        UTL_URL.ESCAPE(NVL(TRIM(p_single_date), ''), TRUE));
            l_url := REPLACE(l_url, '{FROM_DATE}',   UTL_URL.ESCAPE(NVL(TRIM(p_from_date),   ''), TRUE));
            l_url := REPLACE(l_url, '{TO_DATE}',    UTL_URL.ESCAPE(NVL(TRIM(p_to_date),    ''), TRUE));
            l_url := REPLACE(l_url, '{YEAR_MONTH}', UTL_URL.ESCAPE(NVL(TRIM(p_year_month), ''), TRUE));
            l_url := REPLACE(l_url, '{YEAR}',       UTL_URL.ESCAPE(NVL(TRIM(p_year),       ''), TRUE));
            l_url := REPLACE(l_url, '{FROM_YEAR}',  UTL_URL.ESCAPE(NVL(TRIM(p_from_year),  ''), TRUE));
            l_url := REPLACE(l_url, '{TO_YEAR}',    UTL_URL.ESCAPE(NVL(TRIM(p_to_year),    ''), TRUE));
            l_url := REPLACE(l_url, '{LOCATION}',   UTL_URL.ESCAPE(NVL(TRIM(p_location),   ''), TRUE));
            l_url := REPLACE(l_url, '{DEPARTMENT}', UTL_URL.ESCAPE(NVL(TRIM(p_department), ''), TRUE));
            l_url := REPLACE(l_url, '{EMPLOYEE}',   UTL_URL.ESCAPE(NVL(TRIM(p_employee),   ''), TRUE));
            l_url := REPLACE(l_url, '{CATEGORY}',   UTL_URL.ESCAPE(NVL(TRIM(p_category),   ''), TRUE));
            l_url := REPLACE(l_url, '{COM_ID}',     UTL_URL.ESCAPE(NVL(TO_CHAR(p_com_id),  ''), TRUE));
            l_url := REPLACE(l_url, '{USER_ID}',    UTL_URL.ESCAPE(NVL(TO_CHAR(p_emp_id),  ''), TRUE));
        END IF;

        RETURN l_url;
    END build_report_url;

    PROCEDURE log_report_run(
        p_emp_id        IN NUMBER,
        p_com_id        IN NUMBER,
        p_report_id     IN NUMBER,
        p_page_no       IN NUMBER,
        p_param_summary IN VARCHAR2
    ) IS
        PRAGMA AUTONOMOUS_TRANSACTION;
        l_grp    NUMBER;
        l_com    NUMBER;
        l_active VARCHAR2(1);
    BEGIN
        get_emp_context(p_emp_id, l_grp, l_com, l_active);
        INSERT INTO report_run_log (
            emp_id, user_grp_id, com_id, report_id, page_no, param_summary, run_at
        ) VALUES (
            p_emp_id, l_grp, NVL(p_com_id, l_com), p_report_id, p_page_no,
            SUBSTR(p_param_summary, 1, 1000), SYSDATE
        );
        COMMIT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
    END log_report_run;

    FUNCTION toggle_favorite(
        p_emp_id    IN NUMBER,
        p_report_id IN NUMBER
    ) RETURN VARCHAR2 IS
        l_cnt NUMBER;
    BEGIN
        SELECT COUNT(*)
          INTO l_cnt
          FROM report_user_favorite
         WHERE emp_id    = p_emp_id
           AND report_id = p_report_id;

        IF l_cnt > 0 THEN
            DELETE FROM report_user_favorite
             WHERE emp_id    = p_emp_id
               AND report_id = p_report_id;
            RETURN 'N';
        ELSE
            INSERT INTO report_user_favorite (emp_id, report_id, ent_date)
            VALUES (p_emp_id, p_report_id, SYSDATE);
            RETURN 'Y';
        END IF;
    END toggle_favorite;

    ----------------------------------------------------------------------------
    -- 3. APEX AJAX Callback Handlers
    ----------------------------------------------------------------------------

    PROCEDURE ajax_build_report_url(
        p_emp_id IN NUMBER,
        p_com_id IN NUMBER
    ) IS
        l_report_id    NUMBER        := TO_NUMBER(APEX_APPLICATION.G_X01);
        l_from_date    VARCHAR2(40)  := TRIM(APEX_APPLICATION.G_X02);
        l_to_date      VARCHAR2(40)  := TRIM(APEX_APPLICATION.G_X03);
        l_year_month   VARCHAR2(20)  := TRIM(APEX_APPLICATION.G_X04);
        l_from_year    VARCHAR2(10)  := TRIM(APEX_APPLICATION.G_X05);
        l_to_year      VARCHAR2(10)  := TRIM(APEX_APPLICATION.G_X06);
        l_location     VARCHAR2(30)  := TRIM(APEX_APPLICATION.G_X07);
        l_department   VARCHAR2(30)  := TRIM(APEX_APPLICATION.G_X08);
        l_employee     VARCHAR2(30)  := TRIM(APEX_APPLICATION.G_X09);
        l_category     VARCHAR2(40)  := TRIM(APEX_APPLICATION.G_X10);
        l_single_date  VARCHAR2(40)  := CASE
                                            WHEN APEX_APPLICATION.G_F01.COUNT >= 1
                                            THEN TRIM(APEX_APPLICATION.G_F01(1))
                                        END;
        l_year         VARCHAR2(10)  := CASE
                                            WHEN APEX_APPLICATION.G_F01.COUNT >= 2
                                            THEN TRIM(APEX_APPLICATION.G_F01(2))
                                        END;
        l_rep          v_report_catalog%ROWTYPE;
        l_preview_url  VARCHAR2(4000);
        l_full_url     VARCHAR2(4000);
        l_summary      VARCHAR2(1000);

        PROCEDURE add_sum(p_lbl IN VARCHAR2, p_val IN VARCHAR2) IS
        BEGIN
            IF TRIM(p_val) IS NOT NULL THEN
                IF l_summary IS NOT NULL THEN
                    l_summary := l_summary || ' | ';
                END IF;
                l_summary := l_summary || p_lbl || ': ' || TRIM(p_val);
            END IF;
        END add_sum;
    BEGIN
        SELECT *
          INTO l_rep
          FROM v_report_catalog
         WHERE report_id = l_report_id;

        l_preview_url := build_report_url(
            p_emp_id      => p_emp_id,
            p_report_id   => l_report_id,
            p_com_id      => p_com_id,
            p_single_date => l_single_date,
            p_from_date   => l_from_date,
            p_to_date     => l_to_date,
            p_year_month  => l_year_month,
            p_year        => l_year,
            p_from_year   => l_from_year,
            p_to_year     => l_to_year,
            p_location    => l_location,
            p_department  => l_department,
            p_employee    => l_employee,
            p_category    => l_category,
            p_for_preview => 'Y'
        );

        l_full_url := build_report_url(
            p_emp_id      => p_emp_id,
            p_report_id   => l_report_id,
            p_com_id      => p_com_id,
            p_single_date => l_single_date,
            p_from_date   => l_from_date,
            p_to_date     => l_to_date,
            p_year_month  => l_year_month,
            p_year        => l_year,
            p_from_year   => l_from_year,
            p_to_year     => l_to_year,
            p_location    => l_location,
            p_department  => l_department,
            p_employee    => l_employee,
            p_category    => l_category,
            p_for_preview => 'N'
        );

        add_sum('Date',     l_single_date);
        add_sum('Month',    l_year_month);
        add_sum('Year',     l_year);
        add_sum('From',     l_from_date);
        add_sum('To',       l_to_date);
        add_sum('FromYr',   l_from_year);
        add_sum('ToYr',     l_to_year);
        add_sum('LocID',    l_location);
        add_sum('DeptID',   l_department);
        add_sum('EmpID',    l_employee);
        add_sum('Category', l_category);

        log_report_run(
            p_emp_id        => p_emp_id,
            p_com_id        => p_com_id,
            p_report_id     => l_report_id,
            p_page_no       => l_rep.page_no,
            p_param_summary => NVL(l_summary, 'Default Parameters')
        );

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',           TRUE);
        APEX_JSON.WRITE('reportId',     l_rep.report_id);
        APEX_JSON.WRITE('reportName',   l_rep.report_name);
        APEX_JSON.WRITE('openMode',     l_rep.open_mode);
        APEX_JSON.WRITE('targetType',   l_rep.target_type);
        APEX_JSON.WRITE('previewUrl',   l_preview_url);
        APEX_JSON.WRITE('fullUrl',      l_full_url);
        APEX_JSON.WRITE('paramSummary', NVL(l_summary, 'All / Default Filters'));
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_build_report_url;

    PROCEDURE ajax_toggle_favorite(
        p_emp_id IN NUMBER
    ) IS
        l_report_id NUMBER := TO_NUMBER(APEX_APPLICATION.G_X01);
        l_state     VARCHAR2(1);
    BEGIN
        l_state := toggle_favorite(p_emp_id, l_report_id);
        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',        TRUE);
        APEX_JSON.WRITE('reportId',  l_report_id);
        APEX_JSON.WRITE('favorited', l_state = 'Y');
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', SQLERRM);
            APEX_JSON.CLOSE_OBJECT;
    END ajax_toggle_favorite;

    PROCEDURE ajax_get_filter_options(
        p_com_id IN NUMBER
    ) IS
        l_loc_id  NUMBER := CASE WHEN TRIM(APEX_APPLICATION.G_X01) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X01)) END;
        l_dept_id NUMBER := CASE WHEN TRIM(APEX_APPLICATION.G_X02) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X02)) END;
    BEGIN
        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok', TRUE);

        -- Cascading Departments for selected Location & Company
        APEX_JSON.OPEN_ARRAY('departments');
        FOR r IN (
            SELECT d.id,
                   d.dept_name
              FROM departments d
             WHERE (p_com_id IS NULL
                    OR d.com_id = p_com_id
                    OR EXISTS (
                        SELECT 1
                          FROM employees e
                         WHERE e.dept_id = d.id
                           AND e.com_id  = p_com_id
                    ))
               AND (l_loc_id IS NULL
                    OR EXISTS (
                        SELECT 1
                          FROM employees e
                         WHERE e.dept_id   = d.id
                           AND (p_com_id IS NULL OR e.com_id = p_com_id)
                           AND e.branch_id = l_loc_id
                    ))
             ORDER BY UPPER(d.dept_name)
        ) LOOP
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('id',   r.id);
            APEX_JSON.WRITE('name', r.dept_name);
            APEX_JSON.CLOSE_OBJECT;
        END LOOP;
        APEX_JSON.CLOSE_ARRAY;

        -- Cascading Employees for selected Location, Department & Company
        APEX_JSON.OPEN_ARRAY('employees');
        FOR r IN (
            SELECT e.id,
                   TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name) AS emp_label
              FROM employees e
             WHERE (p_com_id  IS NULL OR e.com_id    = p_com_id)
               AND (l_loc_id  IS NULL OR e.branch_id = l_loc_id)
               AND (l_dept_id IS NULL OR e.dept_id   = l_dept_id)
               AND NVL(e.status, 1) = 1
             ORDER BY e.emp_id
        ) LOOP
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('id',   r.id);
            APEX_JSON.WRITE('name', r.emp_label);
            APEX_JSON.CLOSE_OBJECT;
        END LOOP;
        APEX_JSON.CLOSE_ARRAY;

        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', SQLERRM);
            APEX_JSON.CLOSE_OBJECT;
    END ajax_get_filter_options;

    ----------------------------------------------------------------------------
    -- 4. Admin Management APIs
    ----------------------------------------------------------------------------

    PROCEDURE set_group_perm(
        p_user_grp_id IN NUMBER,
        p_report_id   IN NUMBER,
        p_com_id      IN NUMBER   DEFAULT NULL,
        p_can_view    IN VARCHAR2 DEFAULT 'Y',
        p_can_export  IN VARCHAR2 DEFAULT 'Y',
        p_remarks     IN VARCHAR2 DEFAULT NULL,
        p_actor_id    IN NUMBER   DEFAULT NULL
    ) IS
        l_view VARCHAR2(1) := CASE WHEN UPPER(NVL(p_can_view,   'Y')) = 'Y' THEN 'Y' ELSE 'N' END;
        l_exp  VARCHAR2(1) := CASE WHEN UPPER(NVL(p_can_export, 'Y')) = 'Y' THEN 'Y' ELSE 'N' END;
    BEGIN
        MERGE INTO report_group_perm t
        USING (
            SELECT p_user_grp_id AS user_grp_id,
                   p_report_id   AS report_id,
                   p_com_id      AS com_id
              FROM DUAL
        ) s
        ON (    t.user_grp_id    = s.user_grp_id
            AND t.report_id      = s.report_id
            AND NVL(t.com_id,-1) = NVL(s.com_id,-1) )
        WHEN MATCHED THEN
            UPDATE SET t.can_view   = l_view,
                       t.can_export = l_exp,
                       t.remarks    = NVL(p_remarks, t.remarks),
                       t.upd_by     = p_actor_id,
                       t.upd_date   = SYSDATE
        WHEN NOT MATCHED THEN
            INSERT (user_grp_id, report_id, com_id, can_view, can_export, remarks, ent_by, ent_date)
            VALUES (s.user_grp_id, s.report_id, s.com_id, l_view, l_exp, p_remarks, p_actor_id, SYSDATE);
    END set_group_perm;

    PROCEDURE bulk_set_group_perms(
        p_user_grp_id    IN NUMBER,
        p_report_ids_str IN VARCHAR2,
        p_com_id         IN NUMBER   DEFAULT NULL,
        p_actor_id       IN NUMBER   DEFAULT NULL
    ) IS
        l_norm VARCHAR2(4000) := ':' || REPLACE(REPLACE(NVL(TRIM(p_report_ids_str), ''), ',', ':'), ' ', '') || ':';
    BEGIN
        -- Revoke existing group perms for this group+company that are not in the selected list
        UPDATE report_group_perm t
           SET t.can_view = 'N',
               t.upd_by   = p_actor_id,
               t.upd_date = SYSDATE
         WHERE t.user_grp_id    = p_user_grp_id
           AND NVL(t.com_id,-1) = NVL(p_com_id,-1)
           AND INSTR(l_norm, ':' || TO_CHAR(t.report_id) || ':') = 0;

        -- Grant all selected active reports
        FOR r IN (
            SELECT DISTINCT TO_NUMBER(REGEXP_SUBSTR(l_norm, '[^:]+', 1, LEVEL)) AS report_id
              FROM DUAL
            CONNECT BY REGEXP_SUBSTR(l_norm, '[^:]+', 1, LEVEL) IS NOT NULL
        ) LOOP
            IF r.report_id IS NOT NULL THEN
                set_group_perm(
                    p_user_grp_id => p_user_grp_id,
                    p_report_id   => r.report_id,
                    p_com_id      => p_com_id,
                    p_can_view    => 'Y',
                    p_can_export  => 'Y',
                    p_actor_id    => p_actor_id
                );
            END IF;
        END LOOP;
    END bulk_set_group_perms;

    PROCEDURE copy_group_perms(
        p_from_grp_id IN NUMBER,
        p_to_grp_id   IN NUMBER,
        p_com_id      IN NUMBER DEFAULT NULL,
        p_actor_id    IN NUMBER DEFAULT NULL
    ) IS
    BEGIN
        IF p_from_grp_id IS NULL OR p_to_grp_id IS NULL OR p_from_grp_id = p_to_grp_id THEN
            RETURN;
        END IF;

        FOR r IN (
            SELECT report_id, com_id, can_view, can_export, remarks
              FROM report_group_perm
             WHERE user_grp_id = p_from_grp_id
               AND (p_com_id IS NULL OR NVL(com_id, -1) = p_com_id)
        ) LOOP
            set_group_perm(
                p_user_grp_id => p_to_grp_id,
                p_report_id   => r.report_id,
                p_com_id      => NVL(p_com_id, r.com_id),
                p_can_view    => r.can_view,
                p_can_export  => r.can_export,
                p_remarks     => NVL(r.remarks, 'Copied from group ' || p_from_grp_id),
                p_actor_id    => p_actor_id
            );
        END LOOP;
    END copy_group_perms;

    PROCEDURE set_emp_perm(
        p_emp_id      IN NUMBER,
        p_report_id   IN NUMBER,
        p_com_id      IN NUMBER   DEFAULT NULL,
        p_access_mode IN VARCHAR2 DEFAULT 'ALLOW',
        p_can_export  IN VARCHAR2 DEFAULT 'Y',
        p_valid_from  IN DATE     DEFAULT NULL,
        p_valid_to    IN DATE     DEFAULT NULL,
        p_remarks     IN VARCHAR2 DEFAULT NULL,
        p_actor_id    IN NUMBER   DEFAULT NULL
    ) IS
        l_mode VARCHAR2(10) := CASE WHEN UPPER(TRIM(p_access_mode)) = 'DENY' THEN 'DENY' ELSE 'ALLOW' END;
        l_exp  VARCHAR2(1)  := CASE WHEN l_mode = 'DENY' THEN 'N'
                                    WHEN UPPER(NVL(p_can_export, 'Y')) = 'Y' THEN 'Y'
                                    ELSE 'N' END;
    BEGIN
        IF p_valid_from IS NOT NULL AND p_valid_to IS NOT NULL AND p_valid_to < p_valid_from THEN
            RAISE_APPLICATION_ERROR(-20401, 'Valid To date cannot be earlier than Valid From date.');
        END IF;

        MERGE INTO report_emp_perm t
        USING (
            SELECT p_emp_id    AS emp_id,
                   p_report_id AS report_id,
                   p_com_id    AS com_id
              FROM DUAL
        ) s
        ON (    t.emp_id         = s.emp_id
            AND t.report_id      = s.report_id
            AND NVL(t.com_id,-1) = NVL(s.com_id,-1) )
        WHEN MATCHED THEN
            UPDATE SET t.access_mode = l_mode,
                       t.can_export  = l_exp,
                       t.valid_from  = p_valid_from,
                       t.valid_to    = p_valid_to,
                       t.remarks     = p_remarks,
                       t.upd_by      = p_actor_id,
                       t.upd_date    = SYSDATE
        WHEN NOT MATCHED THEN
            INSERT (emp_id, report_id, com_id, access_mode, can_export, valid_from, valid_to, remarks, ent_by, ent_date)
            VALUES (s.emp_id, s.report_id, s.com_id, l_mode, l_exp, p_valid_from, p_valid_to, p_remarks, p_actor_id, SYSDATE);
    END set_emp_perm;

    PROCEDURE remove_emp_perm(
        p_perm_id IN NUMBER
    ) IS
    BEGIN
        DELETE FROM report_emp_perm WHERE perm_id = p_perm_id;
    END remove_emp_perm;

    PROCEDURE set_dashboard_access(
        p_scope_type  IN VARCHAR2,
        p_user_grp_id IN NUMBER   DEFAULT NULL,
        p_emp_id      IN NUMBER   DEFAULT NULL,
        p_com_id      IN NUMBER   DEFAULT NULL,
        p_access_mode IN VARCHAR2 DEFAULT 'ALLOW',
        p_remarks     IN VARCHAR2 DEFAULT NULL,
        p_actor_id    IN NUMBER   DEFAULT NULL
    ) IS
        l_scope VARCHAR2(10) := UPPER(TRIM(p_scope_type));
        l_mode  VARCHAR2(10) := CASE WHEN UPPER(TRIM(p_access_mode)) = 'DENY' THEN 'DENY' ELSE 'ALLOW' END;
        l_grp   NUMBER       := CASE WHEN l_scope = 'GROUP'    THEN p_user_grp_id ELSE NULL END;
        l_emp   NUMBER       := CASE WHEN l_scope = 'EMPLOYEE' THEN p_emp_id      ELSE NULL END;
    BEGIN
        IF l_scope NOT IN ('GROUP', 'EMPLOYEE') THEN
            RAISE_APPLICATION_ERROR(-20402, 'Scope Type must be GROUP or EMPLOYEE.');
        END IF;

        MERGE INTO report_dashboard_access t
        USING (
            SELECT l_scope  AS scope_type,
                   l_grp    AS user_grp_id,
                   l_emp    AS emp_id,
                   p_com_id AS com_id
              FROM DUAL
        ) s
        ON (    t.scope_type          = s.scope_type
            AND NVL(t.user_grp_id,-1) = NVL(s.user_grp_id,-1)
            AND NVL(t.emp_id,-1)      = NVL(s.emp_id,-1)
            AND NVL(t.com_id,-1)      = NVL(s.com_id,-1) )
        WHEN MATCHED THEN
            UPDATE SET t.access_mode = l_mode,
                       t.remarks     = p_remarks,
                       t.upd_by      = p_actor_id,
                       t.upd_date    = SYSDATE
        WHEN NOT MATCHED THEN
            INSERT (scope_type, user_grp_id, emp_id, com_id, access_mode, remarks, ent_by, ent_date)
            VALUES (s.scope_type, s.user_grp_id, s.emp_id, s.com_id, l_mode, p_remarks, p_actor_id, SYSDATE);
    END set_dashboard_access;

    PROCEDURE remove_dashboard_access(
        p_access_id IN NUMBER
    ) IS
    BEGIN
        DELETE FROM report_dashboard_access WHERE access_id = p_access_id;
    END remove_dashboard_access;

    ----------------------------------------------------------------------------
    -- 5. Report Master CRUD & AJAX Handlers (Called from Pages 1001 & 1003)
    ----------------------------------------------------------------------------

    PROCEDURE ajax_save_report(
        p_actor_id IN NUMBER
    ) IS
        l_clob            CLOB;
        l_report_id       NUMBER;
        l_is_new          BOOLEAN := FALSE;
        l_code            VARCHAR2(40);
        l_name            VARCHAR2(100);
        l_desc            VARCHAR2(400);
        l_rep_typ         VARCHAR2(30);
        l_sl              NUMBER;
        l_status          VARCHAR2(5);
        l_show_dash       VARCHAR2(1);
        l_com_id          NUMBER;
        l_icon_class      VARCHAR2(60);
        l_badge_color     VARCHAR2(20);
        l_target_type     VARCHAR2(20);
        l_page_no         NUMBER;
        l_report_url      VARCHAR2(1000);
        l_open_mode       VARCHAR2(20);
        l_extra_request   VARCHAR2(60);

        l_use_sd          VARCHAR2(1);
        l_use_ym          VARCHAR2(1);
        l_use_dr          VARCHAR2(1);
        l_use_yr          VARCHAR2(1);
        l_use_y           VARCHAR2(1);
        l_use_loc         VARCHAR2(1);
        l_use_dept        VARCHAR2(1);
        l_use_emp         VARCHAR2(1);
        l_use_cat         VARCHAR2(1);

        l_item_sd         VARCHAR2(60);
        l_item_ym         VARCHAR2(60);
        l_item_y          VARCHAR2(60);
        l_item_fd         VARCHAR2(60);
        l_item_td         VARCHAR2(60);
        l_item_fy         VARCHAR2(60);
        l_item_ty         VARCHAR2(60);
        l_item_loc        VARCHAR2(60);
        l_item_dept       VARCHAR2(60);
        l_item_emp        VARCHAR2(60);
        l_item_cat        VARCHAR2(60);

        l_dup_cnt         NUMBER := 0;
        l_grp_cnt         PLS_INTEGER := 0;
        l_gid             NUMBER;

        FUNCTION norm_use(p_v IN VARCHAR2) RETURN VARCHAR2 IS
            v VARCHAR2(10) := UPPER(TRIM(NVL(p_v, 'N')));
        BEGIN
            IF v IN ('O', 'R') THEN RETURN v; END IF;
            RETURN 'N';
        END norm_use;

        FUNCTION norm_item(p_v IN VARCHAR2) RETURN VARCHAR2 IS
            v VARCHAR2(60) := UPPER(TRIM(p_v));
        BEGIN
            RETURN v;
        END norm_item;
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Only Report Administrators can create or modify reports.');
        END IF;

        l_clob := APEX_APPLICATION.G_CLOB_01;
        IF l_clob IS NULL OR DBMS_LOB.GETLENGTH(l_clob) = 0 THEN
            l_clob := APEX_APPLICATION.G_X01;
        END IF;

        IF l_clob IS NULL OR DBMS_LOB.GETLENGTH(l_clob) = 0 THEN
            RAISE_APPLICATION_ERROR(-20400, 'Empty report payload.');
        END IF;

        APEX_JSON.PARSE(l_clob);

        l_report_id     := APEX_JSON.GET_NUMBER('reportId');
        l_code          := UPPER(TRIM(APEX_JSON.GET_VARCHAR2('reportCode')));
        l_name          := TRIM(APEX_JSON.GET_VARCHAR2('reportName'));
        l_desc          := TRIM(APEX_JSON.GET_VARCHAR2('description'));
        l_rep_typ       := UPPER(TRIM(NVL(APEX_JSON.GET_VARCHAR2('repTyp'), 'GENERAL')));
        l_sl            := NVL(APEX_JSON.GET_NUMBER('sl'), 100);
        l_status        := CASE WHEN UPPER(TRIM(NVL(APEX_JSON.GET_VARCHAR2('status'), 'A'))) = 'I' THEN 'I' ELSE 'A' END;
        l_show_dash     := CASE WHEN UPPER(TRIM(NVL(APEX_JSON.GET_VARCHAR2('showInDashboard'), 'Y'))) = 'N' THEN 'N' ELSE 'Y' END;
        l_com_id        := APEX_JSON.GET_NUMBER('comId');
        l_icon_class    := NVL(TRIM(APEX_JSON.GET_VARCHAR2('iconClass')), 'fa-file-text-o');
        l_badge_color   := LOWER(NVL(TRIM(APEX_JSON.GET_VARCHAR2('badgeColor')), 'blue'));
        l_target_type   := CASE WHEN UPPER(TRIM(NVL(APEX_JSON.GET_VARCHAR2('targetType'), 'APEX_PAGE'))) = 'EXTERNAL_URL' THEN 'EXTERNAL_URL' ELSE 'APEX_PAGE' END;
        l_page_no       := APEX_JSON.GET_NUMBER('pageNo');
        l_report_url    := TRIM(APEX_JSON.GET_VARCHAR2('reportUrl'));
        l_open_mode     := UPPER(TRIM(NVL(APEX_JSON.GET_VARCHAR2('openMode'), 'PREVIEW')));
        l_extra_request := TRIM(APEX_JSON.GET_VARCHAR2('extraRequest'));

        IF l_open_mode NOT IN ('PREVIEW', 'NEW_TAB', 'SAME_TAB') THEN
            l_open_mode := 'PREVIEW';
        END IF;

        l_use_sd   := norm_use(APEX_JSON.GET_VARCHAR2('useSingleDate'));
        l_use_ym   := norm_use(APEX_JSON.GET_VARCHAR2('useYearMonth'));
        l_use_y    := norm_use(APEX_JSON.GET_VARCHAR2('useYear'));
        l_use_dr   := norm_use(APEX_JSON.GET_VARCHAR2('useDateRange'));
        l_use_yr   := norm_use(APEX_JSON.GET_VARCHAR2('useYearRange'));
        l_use_loc  := norm_use(APEX_JSON.GET_VARCHAR2('useLocation'));
        l_use_dept := norm_use(APEX_JSON.GET_VARCHAR2('useDepartment'));
        l_use_emp  := norm_use(APEX_JSON.GET_VARCHAR2('useEmployee'));
        l_use_cat  := norm_use(APEX_JSON.GET_VARCHAR2('useCategory'));

        l_item_sd   := norm_item(APEX_JSON.GET_VARCHAR2('itemSingleDate'));
        l_item_ym   := norm_item(APEX_JSON.GET_VARCHAR2('itemYearMonth'));
        l_item_y    := norm_item(APEX_JSON.GET_VARCHAR2('itemYear'));
        l_item_fd   := norm_item(APEX_JSON.GET_VARCHAR2('itemFromDate'));
        l_item_td   := norm_item(APEX_JSON.GET_VARCHAR2('itemToDate'));
        l_item_fy   := norm_item(APEX_JSON.GET_VARCHAR2('itemFromYear'));
        l_item_ty   := norm_item(APEX_JSON.GET_VARCHAR2('itemToYear'));
        l_item_loc  := norm_item(APEX_JSON.GET_VARCHAR2('itemLocation'));
        l_item_dept := norm_item(APEX_JSON.GET_VARCHAR2('itemDepartment'));
        l_item_emp  := norm_item(APEX_JSON.GET_VARCHAR2('itemEmployee'));
        l_item_cat  := norm_item(APEX_JSON.GET_VARCHAR2('itemCategory'));

        -- Validations
        IF l_name IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Report Name is required.');
        END IF;

        IF l_code IS NOT NULL THEN
            SELECT COUNT(*)
              INTO l_dup_cnt
              FROM reports r
             WHERE UPPER(TRIM(r.report_code)) = l_code
               AND (l_report_id IS NULL OR r.report_id <> l_report_id);
            IF l_dup_cnt > 0 THEN
                RAISE_APPLICATION_ERROR(-20400, 'Report Code "' || l_code || '" already exists.');
            END IF;
        END IF;

        IF l_target_type = 'APEX_PAGE' THEN
            IF l_page_no IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target APEX Page Number is required.');
            END IF;
            IF l_use_sd <> 'N' AND l_item_sd IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Name for Single Date is required (e.g. P' || l_page_no || '_ATT_DATE).');
            END IF;
            IF l_use_ym <> 'N' AND l_item_ym IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Name for Year Month is required (e.g. P' || l_page_no || '_YEAR_MONTH).');
            END IF;
            IF l_use_y <> 'N' AND l_item_y IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Name for Year is required (e.g. P' || l_page_no || '_YEAR).');
            END IF;
            IF l_use_dr <> 'N' AND (l_item_fd IS NULL OR l_item_td IS NULL) THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Names for both From Date and To Date are required.');
            END IF;
            IF l_use_yr <> 'N' AND (l_item_fy IS NULL OR l_item_ty IS NULL) THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Names for both From Year and To Year are required.');
            END IF;
            IF l_use_loc <> 'N' AND l_item_loc IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Name for Location is required.');
            END IF;
            IF l_use_dept <> 'N' AND l_item_dept IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Name for Department is required.');
            END IF;
            IF l_use_emp <> 'N' AND l_item_emp IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Name for Employee is required.');
            END IF;
            IF l_use_cat <> 'N' AND l_item_cat IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Target Item Name for Category is required.');
            END IF;
        ELSE
            IF l_report_url IS NULL THEN
                RAISE_APPLICATION_ERROR(-20400, 'Report URL is required for External / Jasper reports.');
            END IF;
        END IF;

        IF l_report_id IS NULL THEN
            l_is_new := TRUE;
            INSERT INTO reports (
                report_code, report_name, description, rep_typ, sl, status,
                show_in_dashboard, com_id, icon_class, badge_color,
                target_type, page_no, report_url, open_mode, extra_request,
                use_single_date, use_year_month, use_year, use_date_range, use_year_range,
                use_location, use_department, use_employee, use_category,
                item_single_date, item_year_month, item_year, item_from_date, item_to_date,
                item_from_year, item_to_year, item_location, item_department,
                item_employee, item_category,
                ent_by, ent_date
            ) VALUES (
                l_code, l_name, l_desc, l_rep_typ, l_sl, l_status,
                l_show_dash, l_com_id, l_icon_class, l_badge_color,
                l_target_type, l_page_no, l_report_url, l_open_mode, l_extra_request,
                l_use_sd, l_use_ym, l_use_y, l_use_dr, l_use_yr,
                l_use_loc, l_use_dept, l_use_emp, l_use_cat,
                l_item_sd, l_item_ym, l_item_y, l_item_fd, l_item_td,
                l_item_fy, l_item_ty, l_item_loc, l_item_dept,
                l_item_emp, l_item_cat,
                p_actor_id, SYSDATE
            ) RETURNING report_id INTO l_report_id;
        ELSE
            UPDATE reports
               SET report_code       = l_code,
                   report_name       = l_name,
                   description       = l_desc,
                   rep_typ           = l_rep_typ,
                   sl                = l_sl,
                   status            = l_status,
                   show_in_dashboard = l_show_dash,
                   com_id            = l_com_id,
                   icon_class        = l_icon_class,
                   badge_color       = l_badge_color,
                   target_type       = l_target_type,
                   page_no           = l_page_no,
                   report_url        = l_report_url,
                   open_mode         = l_open_mode,
                   extra_request     = l_extra_request,
                   use_single_date   = l_use_sd,
                   use_year_month    = l_use_ym,
                   use_year          = l_use_y,
                   use_date_range    = l_use_dr,
                   use_year_range    = l_use_yr,
                   use_location      = l_use_loc,
                   use_department    = l_use_dept,
                   use_employee      = l_use_emp,
                   use_category      = l_use_cat,
                   item_single_date  = l_item_sd,
                   item_year_month   = l_item_ym,
                   item_year         = l_item_y,
                   item_from_date    = l_item_fd,
                   item_to_date      = l_item_td,
                   item_from_year    = l_item_fy,
                   item_to_year      = l_item_ty,
                   item_location     = l_item_loc,
                   item_department   = l_item_dept,
                   item_employee     = l_item_emp,
                   item_category     = l_item_cat,
                   upd_by            = p_actor_id,
                   upd_date          = SYSDATE
             WHERE report_id = l_report_id;

            IF SQL%ROWCOUNT = 0 THEN
                RAISE_APPLICATION_ERROR(-20404, 'Report ID ' || l_report_id || ' not found.');
            END IF;
        END IF;

        -- Optional Quick Group Grants from Page 1003
        IF APEX_JSON.DOES_EXIST('grantGroupIds') THEN
            l_grp_cnt := NVL(APEX_JSON.GET_COUNT('grantGroupIds'), 0);
            IF NOT l_is_new THEN
                -- Sync global group grants for non-Super-Admin groups when edited from Page 1003
                UPDATE report_group_perm
                   SET can_view = 'N',
                       upd_by   = p_actor_id,
                       upd_date = SYSDATE
                 WHERE report_id = l_report_id
                   AND NVL(com_id, -1) = NVL(l_com_id, -1);
            END IF;

            FOR i IN 1 .. l_grp_cnt LOOP
                l_gid := APEX_JSON.GET_NUMBER('grantGroupIds[%d]', i);
                IF l_gid IS NOT NULL AND l_gid <> c_super_admin_grp THEN
                    set_group_perm(
                        p_user_grp_id => l_gid,
                        p_report_id   => l_report_id,
                        p_com_id      => l_com_id,
                        p_can_view    => 'Y',
                        p_can_export  => 'Y',
                        p_remarks     => 'Assigned via Report Setup (Page 1003)',
                        p_actor_id    => p_actor_id
                    );
                END IF;
            END LOOP;
        END IF;

        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',       TRUE);
        APEX_JSON.WRITE('isNew',    l_is_new);
        APEX_JSON.WRITE('reportId', l_report_id);
        APEX_JSON.WRITE('message',  CASE WHEN l_is_new THEN 'Report "' || l_name || '" created successfully.' ELSE 'Report "' || l_name || '" updated successfully.' END);
        APEX_JSON.WRITE('listUrl',  APEX_PAGE.GET_URL(p_page => 1001));
        APEX_JSON.WRITE('editUrl',  APEX_PAGE.GET_URL(p_page => 1003, p_clear_cache => '1003', p_items => 'P1003_REPORT_ID', p_values => TO_CHAR(l_report_id)));
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_save_report;

    PROCEDURE ajax_toggle_report_status(
        p_actor_id IN NUMBER
    ) IS
        l_report_id  NUMBER := TO_NUMBER(APEX_APPLICATION.G_X01);
        l_cur_status VARCHAR2(10);
        l_new_status VARCHAR2(5);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;

        SELECT UPPER(TRIM(NVL(status, 'A')))
          INTO l_cur_status
          FROM reports
         WHERE report_id = l_report_id;

        l_new_status := CASE WHEN l_cur_status IN ('A', 'Y', '1', 'ACTIVE') THEN 'I' ELSE 'A' END;

        UPDATE reports
           SET status   = l_new_status,
               upd_by   = p_actor_id,
               upd_date = SYSDATE
         WHERE report_id = l_report_id;

        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',          TRUE);
        APEX_JSON.WRITE('reportId',    l_report_id);
        APEX_JSON.WRITE('status',      l_new_status);
        APEX_JSON.WRITE('isActive',    l_new_status = 'A');
        APEX_JSON.WRITE('statusLabel', CASE WHEN l_new_status = 'A' THEN 'Active' ELSE 'Inactive' END);
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_toggle_report_status;

    PROCEDURE ajax_duplicate_report(
        p_actor_id IN NUMBER
    ) IS
        l_src_id  NUMBER := TO_NUMBER(APEX_APPLICATION.G_X01);
        l_src     reports%ROWTYPE;
        l_new_id  NUMBER;
        l_new_cd  VARCHAR2(40);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;

        SELECT * INTO l_src FROM reports WHERE report_id = l_src_id;

        IF l_src.report_code IS NOT NULL THEN
            l_new_cd := SUBSTR(l_src.report_code, 1, 28) || '_CPY_' || TO_CHAR(SYSDATE, 'HH24MISS');
        END IF;

        INSERT INTO reports (
            report_code, report_name, description, rep_typ, sl, status,
            show_in_dashboard, com_id, icon_class, badge_color,
            target_type, page_no, report_url, open_mode, extra_request,
            use_single_date, use_year_month, use_year, use_date_range, use_year_range,
            use_location, use_department, use_employee, use_category,
            item_single_date, item_year_month, item_year, item_from_date, item_to_date,
            item_from_year, item_to_year, item_location, item_department,
            item_employee, item_category,
            ent_by, ent_date
        ) VALUES (
            l_new_cd, SUBSTR(l_src.report_name, 1, 90) || ' (Copy)', l_src.description, l_src.rep_typ,
            NVL(l_src.sl, 100) + 1, 'I',
            l_src.show_in_dashboard, l_src.com_id, l_src.icon_class, l_src.badge_color,
            l_src.target_type, l_src.page_no, l_src.report_url, l_src.open_mode, l_src.extra_request,
            l_src.use_single_date, l_src.use_year_month, l_src.use_year, l_src.use_date_range, l_src.use_year_range,
            l_src.use_location, l_src.use_department, l_src.use_employee, l_src.use_category,
            l_src.item_single_date, l_src.item_year_month, l_src.item_year, l_src.item_from_date, l_src.item_to_date,
            l_src.item_from_year, l_src.item_to_year, l_src.item_location, l_src.item_department,
            l_src.item_employee, l_src.item_category,
            p_actor_id, SYSDATE
        ) RETURNING report_id INTO l_new_id;

        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',          TRUE);
        APEX_JSON.WRITE('newReportId', l_new_id);
        APEX_JSON.WRITE('editUrl',     APEX_PAGE.GET_URL(p_page => 1003, p_clear_cache => '1003', p_items => 'P1003_REPORT_ID', p_values => TO_CHAR(l_new_id)));
        APEX_JSON.WRITE('message',     'Duplicated as inactive draft. Opening editor...');
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_duplicate_report;

    PROCEDURE ajax_delete_report(
        p_actor_id IN NUMBER
    ) IS
        l_report_id NUMBER := TO_NUMBER(APEX_APPLICATION.G_X01);
        l_name      VARCHAR2(100);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;

        SELECT report_name INTO l_name FROM reports WHERE report_id = l_report_id;
        DELETE FROM reports WHERE report_id = l_report_id;
        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',       TRUE);
        APEX_JSON.WRITE('reportId', l_report_id);
        APEX_JSON.WRITE('message',  'Deleted report "' || l_name || '".');
        APEX_JSON.WRITE('listUrl',  APEX_PAGE.GET_URL(p_page => 1001));
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_delete_report;

    ----------------------------------------------------------------------------
    -- 6. Permission Manager AJAX Handlers (Called from Page 1002)
    ----------------------------------------------------------------------------

    FUNCTION parse_flex_date(p_str IN VARCHAR2) RETURN DATE IS
        l_s VARCHAR2(40) := TRIM(p_str);
    BEGIN
        IF l_s IS NULL THEN
            RETURN NULL;
        ELSIF REGEXP_LIKE(l_s, '^\d{4}-\d{2}-\d{2}$') THEN
            RETURN TO_DATE(l_s, 'YYYY-MM-DD');
        ELSE
            RETURN TO_DATE(l_s, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH');
        END IF;
    END parse_flex_date;

    PROCEDURE write_emp_perm_rows_json IS
    BEGIN
        APEX_JSON.OPEN_ARRAY('rows');
        FOR r IN (
            SELECT ep.perm_id,
                   ep.emp_id,
                   TRIM(e.emp_id)                                   AS emp_code,
                   TRIM(e.f_name || ' ' || e.l_name)                AS emp_name,
                   NVL(ug.group_name, 'Default')                    AS group_name,
                   ep.report_id,
                   rep.report_name,
                   NVL(rep.rep_typ, 'GENERAL')                      AS rep_typ,
                   ep.com_id,
                   NVL(c.name, 'All Companies')                     AS com_name,
                   ep.access_mode,
                   ep.can_export,
                   TO_CHAR(ep.valid_from, 'YYYY-MM-DD')             AS valid_from_iso,
                   TO_CHAR(ep.valid_to,   'YYYY-MM-DD')             AS valid_to_iso,
                   TO_CHAR(ep.valid_from, 'DD-MON-YYYY')            AS valid_from_disp,
                   TO_CHAR(ep.valid_to,   'DD-MON-YYYY')            AS valid_to_disp,
                   CASE
                       WHEN ep.valid_to   IS NOT NULL AND TRUNC(SYSDATE) > TRUNC(ep.valid_to)   THEN 'Expired'
                       WHEN ep.valid_from IS NOT NULL AND TRUNC(SYSDATE) < TRUNC(ep.valid_from) THEN 'Scheduled'
                       ELSE 'Active'
                   END                                              AS validity_status,
                   ep.remarks
              FROM report_emp_perm ep
              JOIN employees e ON e.id = ep.emp_id
              JOIN reports rep ON rep.report_id = ep.report_id
              LEFT JOIN user_group ug ON ug.id = e.user_grp
              LEFT JOIN company c     ON c.id  = ep.com_id
             ORDER BY NVL(ep.upd_date, ep.ent_date) DESC, ep.perm_id DESC
        ) LOOP
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('permId',         r.perm_id);
            APEX_JSON.WRITE('empId',          r.emp_id);
            APEX_JSON.WRITE('empCode',        r.emp_code);
            APEX_JSON.WRITE('empName',        r.emp_name);
            APEX_JSON.WRITE('groupName',      r.group_name);
            APEX_JSON.WRITE('reportId',       r.report_id);
            APEX_JSON.WRITE('reportName',     r.report_name);
            APEX_JSON.WRITE('repTyp',         r.rep_typ);
            APEX_JSON.WRITE('comId',          r.com_id);
            APEX_JSON.WRITE('comName',        r.com_name);
            APEX_JSON.WRITE('accessMode',     r.access_mode);
            APEX_JSON.WRITE('canExport',      r.can_export);
            APEX_JSON.WRITE('validFromIso',   r.valid_from_iso);
            APEX_JSON.WRITE('validToIso',     r.valid_to_iso);
            APEX_JSON.WRITE('validFromDisp',  r.valid_from_disp);
            APEX_JSON.WRITE('validToDisp',    r.valid_to_disp);
            APEX_JSON.WRITE('validityStatus', r.validity_status);
            APEX_JSON.WRITE('remarks',        r.remarks);
            APEX_JSON.CLOSE_OBJECT;
        END LOOP;
        APEX_JSON.CLOSE_ARRAY;
    END write_emp_perm_rows_json;

    PROCEDURE write_dash_rule_rows_json IS
    BEGIN
        APEX_JSON.OPEN_ARRAY('rows');
        FOR r IN (
            SELECT d.access_id,
                   d.scope_type,
                   d.user_grp_id,
                   d.emp_id,
                   CASE
                       WHEN d.scope_type = 'GROUP'    THEN ug.group_name
                       WHEN d.scope_type = 'EMPLOYEE' THEN TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name)
                   END                           AS target_name,
                   d.com_id,
                   NVL(c.name, 'All Companies')  AS com_name,
                   d.access_mode,
                   d.remarks
              FROM report_dashboard_access d
              LEFT JOIN user_group ug ON ug.id = d.user_grp_id
              LEFT JOIN employees e   ON e.id  = d.emp_id
              LEFT JOIN company c     ON c.id  = d.com_id
             ORDER BY d.scope_type, NVL(d.upd_date, d.ent_date) DESC, d.access_id DESC
        ) LOOP
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('accessId',   r.access_id);
            APEX_JSON.WRITE('scopeType',  r.scope_type);
            APEX_JSON.WRITE('userGrpId',  r.user_grp_id);
            APEX_JSON.WRITE('empId',      r.emp_id);
            APEX_JSON.WRITE('targetName', r.target_name);
            APEX_JSON.WRITE('comId',      r.com_id);
            APEX_JSON.WRITE('comName',    r.com_name);
            APEX_JSON.WRITE('accessMode', r.access_mode);
            APEX_JSON.WRITE('remarks',    r.remarks);
            APEX_JSON.CLOSE_OBJECT;
        END LOOP;
        APEX_JSON.CLOSE_ARRAY;
    END write_dash_rule_rows_json;

    PROCEDURE ajax_get_group_perms(
        p_actor_id IN NUMBER
    ) IS
        l_grp_id NUMBER := TO_NUMBER(TRIM(APEX_APPLICATION.G_X01));
        l_com_id NUMBER := CASE WHEN TRIM(APEX_APPLICATION.G_X02) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X02)) END;
        l_gname  VARCHAR2(100);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;

        SELECT group_name INTO l_gname FROM user_group WHERE id = l_grp_id;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',           TRUE);
        APEX_JSON.WRITE('groupId',      l_grp_id);
        APEX_JSON.WRITE('groupName',    l_gname);
        APEX_JSON.WRITE('isSuperAdmin', l_grp_id = c_super_admin_grp);
        APEX_JSON.OPEN_ARRAY('reportIds');
        IF l_grp_id = c_super_admin_grp THEN
            FOR r IN (SELECT report_id FROM v_report_catalog WHERE is_active = 'Y' ORDER BY sl) LOOP
                APEX_JSON.WRITE(r.report_id);
            END LOOP;
        ELSE
            FOR r IN (
                SELECT gp.report_id
                  FROM report_group_perm gp
                 WHERE gp.user_grp_id    = l_grp_id
                   AND gp.can_view       = 'Y'
                   AND NVL(gp.com_id,-1) = NVL(l_com_id, -1)
                 ORDER BY gp.report_id
            ) LOOP
                APEX_JSON.WRITE(r.report_id);
            END LOOP;
        END IF;
        APEX_JSON.CLOSE_ARRAY;
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_get_group_perms;

    PROCEDURE ajax_save_group_perms(
        p_actor_id IN NUMBER
    ) IS
        l_grp_id  NUMBER        := TO_NUMBER(TRIM(APEX_APPLICATION.G_X01));
        l_com_id  NUMBER        := CASE WHEN TRIM(APEX_APPLICATION.G_X02) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X02)) END;
        l_ids_csv VARCHAR2(4000):= TRIM(APEX_APPLICATION.G_X03);
        l_cnt     NUMBER        := 0;
        l_gname   VARCHAR2(100);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;
        IF l_grp_id = c_super_admin_grp THEN
            RAISE_APPLICATION_ERROR(-20400, 'Super Admin always has automatic full access.');
        END IF;

        SELECT group_name INTO l_gname FROM user_group WHERE id = l_grp_id;

        bulk_set_group_perms(
            p_user_grp_id    => l_grp_id,
            p_report_ids_str => l_ids_csv,
            p_com_id         => l_com_id,
            p_actor_id       => p_actor_id
        );
        COMMIT;

        SELECT COUNT(*)
          INTO l_cnt
          FROM report_group_perm
         WHERE user_grp_id    = l_grp_id
           AND can_view       = 'Y'
           AND NVL(com_id,-1) = NVL(l_com_id, -1);

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',        TRUE);
        APEX_JSON.WRITE('groupId',   l_grp_id);
        APEX_JSON.WRITE('count',     l_cnt);
        APEX_JSON.WRITE('message',   'Saved ' || l_cnt || ' report permission(s) for "' || l_gname || '".');
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_save_group_perms;

    PROCEDURE ajax_copy_group_perms(
        p_actor_id IN NUMBER
    ) IS
        l_from_grp NUMBER := TO_NUMBER(TRIM(APEX_APPLICATION.G_X01));
        l_to_grp   NUMBER := TO_NUMBER(TRIM(APEX_APPLICATION.G_X02));
        l_com_id   NUMBER := CASE WHEN TRIM(APEX_APPLICATION.G_X03) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X03)) END;
        l_cnt      NUMBER := 0;
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;
        IF l_to_grp = c_super_admin_grp THEN
            RAISE_APPLICATION_ERROR(-20400, 'Cannot overwrite Super Admin group.');
        END IF;
        IF l_from_grp IS NULL OR l_to_grp IS NULL OR l_from_grp = l_to_grp THEN
            RAISE_APPLICATION_ERROR(-20400, 'Select a different source group to copy from.');
        END IF;

        copy_group_perms(
            p_from_grp_id => l_from_grp,
            p_to_grp_id   => l_to_grp,
            p_com_id      => l_com_id,
            p_actor_id    => p_actor_id
        );
        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',      TRUE);
        APEX_JSON.WRITE('groupId', l_to_grp);
        APEX_JSON.OPEN_ARRAY('reportIds');
        FOR r IN (
            SELECT gp.report_id
              FROM report_group_perm gp
             WHERE gp.user_grp_id    = l_to_grp
               AND gp.can_view       = 'Y'
               AND NVL(gp.com_id,-1) = NVL(l_com_id, -1)
             ORDER BY gp.report_id
        ) LOOP
            l_cnt := l_cnt + 1;
            APEX_JSON.WRITE(r.report_id);
        END LOOP;
        APEX_JSON.CLOSE_ARRAY;
        APEX_JSON.WRITE('count',   l_cnt);
        APEX_JSON.WRITE('message', 'Copied permissions (' || l_cnt || ' active reports).');
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_copy_group_perms;

    PROCEDURE ajax_save_emp_perm(
        p_actor_id IN NUMBER
    ) IS
        l_emp_id    NUMBER        := TO_NUMBER(TRIM(APEX_APPLICATION.G_X01));
        l_rep_id    NUMBER        := TO_NUMBER(TRIM(APEX_APPLICATION.G_X02));
        l_com_id    NUMBER        := CASE WHEN TRIM(APEX_APPLICATION.G_X03) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X03)) END;
        l_mode      VARCHAR2(10)  := UPPER(TRIM(NVL(APEX_APPLICATION.G_X04, 'ALLOW')));
        l_export    VARCHAR2(1)   := UPPER(TRIM(NVL(APEX_APPLICATION.G_X05, 'Y')));
        l_vfrom     DATE          := parse_flex_date(APEX_APPLICATION.G_X06);
        l_vto       DATE          := parse_flex_date(APEX_APPLICATION.G_X07);
        l_remarks   VARCHAR2(200) := TRIM(APEX_APPLICATION.G_X08);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;
        IF l_emp_id IS NULL OR l_rep_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Please select both Employee and Report.');
        END IF;

        set_emp_perm(
            p_emp_id      => l_emp_id,
            p_report_id   => l_rep_id,
            p_com_id      => l_com_id,
            p_access_mode => l_mode,
            p_can_export  => l_export,
            p_valid_from  => l_vfrom,
            p_valid_to    => l_vto,
            p_remarks     => l_remarks,
            p_actor_id    => p_actor_id
        );
        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',      TRUE);
        APEX_JSON.WRITE('message', 'Saved employee override (' || l_mode || ').');
        write_emp_perm_rows_json;
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_save_emp_perm;

    PROCEDURE ajax_delete_emp_perm(
        p_actor_id IN NUMBER
    ) IS
        l_perm_id NUMBER := TO_NUMBER(TRIM(APEX_APPLICATION.G_X01));
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;

        remove_emp_perm(l_perm_id);
        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',      TRUE);
        APEX_JSON.WRITE('message', 'Employee override removed. User now inherits group permission.');
        write_emp_perm_rows_json;
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_delete_emp_perm;

    PROCEDURE ajax_save_dash_access(
        p_actor_id IN NUMBER
    ) IS
        l_scope   VARCHAR2(10)  := UPPER(TRIM(APEX_APPLICATION.G_X01));
        l_grp_id  NUMBER        := CASE WHEN TRIM(APEX_APPLICATION.G_X02) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X02)) END;
        l_emp_id  NUMBER        := CASE WHEN TRIM(APEX_APPLICATION.G_X03) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X03)) END;
        l_com_id  NUMBER        := CASE WHEN TRIM(APEX_APPLICATION.G_X04) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X04)) END;
        l_mode    VARCHAR2(10)  := UPPER(TRIM(NVL(APEX_APPLICATION.G_X05, 'ALLOW')));
        l_remarks VARCHAR2(200) := TRIM(APEX_APPLICATION.G_X06);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;
        IF l_scope = 'GROUP' AND l_grp_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Please select a User Group.');
        END IF;
        IF l_scope = 'EMPLOYEE' AND l_emp_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Please select an Employee.');
        END IF;

        set_dashboard_access(
            p_scope_type  => l_scope,
            p_user_grp_id => l_grp_id,
            p_emp_id      => l_emp_id,
            p_com_id      => l_com_id,
            p_access_mode => l_mode,
            p_remarks     => l_remarks,
            p_actor_id    => p_actor_id
        );
        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',      TRUE);
        APEX_JSON.WRITE('message', 'Saved dashboard visibility rule (' || l_scope || ' -> ' || l_mode || ').');
        write_dash_rule_rows_json;
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_save_dash_access;

    PROCEDURE ajax_delete_dash_access(
        p_actor_id IN NUMBER
    ) IS
        l_access_id NUMBER := TO_NUMBER(TRIM(APEX_APPLICATION.G_X01));
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;

        remove_dashboard_access(l_access_id);
        COMMIT;

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',      TRUE);
        APEX_JSON.WRITE('message', 'Dashboard visibility rule removed (reverted to Auto mode).');
        write_dash_rule_rows_json;
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_delete_dash_access;

    PROCEDURE ajax_simulate_user(
        p_actor_id IN NUMBER
    ) IS
        l_emp_id     NUMBER := TO_NUMBER(TRIM(APEX_APPLICATION.G_X01));
        l_com_id     NUMBER := CASE WHEN TRIM(APEX_APPLICATION.G_X02) IS NOT NULL THEN TO_NUMBER(TRIM(APEX_APPLICATION.G_X02)) END;
        l_emp_name   VARCHAR2(200);
        l_emp_code   VARCHAR2(40);
        l_grp_name   VARCHAR2(100);
        l_eff_com    NUMBER;
        l_com_name   VARCHAR2(150) := 'All Companies';
        l_dash_allow VARCHAR2(1);
        l_dash_rsn   VARCHAR2(60);
        l_allow_cnt  PLS_INTEGER := 0;
        l_total_cnt  PLS_INTEGER := 0;
        l_acc        VARCHAR2(1);
        l_rsn        VARCHAR2(60);
    BEGIN
        IF is_report_admin(p_actor_id) <> 'Y' THEN
            RAISE_APPLICATION_ERROR(-20403, 'Unauthorized.');
        END IF;
        IF l_emp_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20400, 'Please select an Employee to simulate.');
        END IF;

        SELECT TRIM(e.f_name || ' ' || e.l_name),
               TRIM(e.emp_id),
               NVL(ug.group_name, 'Default'),
               NVL(l_com_id, e.com_id)
          INTO l_emp_name, l_emp_code, l_grp_name, l_eff_com
          FROM employees e
          LEFT JOIN user_group ug ON ug.id = e.user_grp
         WHERE e.id = l_emp_id;

        IF l_eff_com IS NOT NULL THEN
            BEGIN
                SELECT name INTO l_com_name FROM company WHERE id = l_eff_com;
            EXCEPTION
                WHEN NO_DATA_FOUND THEN NULL;
            END;
        END IF;

        l_dash_allow := can_show_dashboard(l_emp_id, l_eff_com);
        l_dash_rsn   := get_dashboard_reason(l_emp_id, l_eff_com);

        APEX_JSON.OPEN_OBJECT;
        APEX_JSON.WRITE('ok',               TRUE);
        APEX_JSON.WRITE('empId',            l_emp_id);
        APEX_JSON.WRITE('empName',          l_emp_name);
        APEX_JSON.WRITE('empCode',          l_emp_code);
        APEX_JSON.WRITE('groupName',        l_grp_name);
        APEX_JSON.WRITE('comId',            l_eff_com);
        APEX_JSON.WRITE('comName',          l_com_name);
        APEX_JSON.WRITE('dashboardAllowed', l_dash_allow = 'Y');
        APEX_JSON.WRITE('dashboardReason',  l_dash_rsn);

        APEX_JSON.OPEN_ARRAY('reports');
        FOR r IN (
            SELECT rc.report_id, rc.report_name, rc.rep_typ, rc.page_no
              FROM v_report_catalog rc
             WHERE rc.is_active = 'Y'
             ORDER BY rc.sl, rc.report_name
        ) LOOP
            l_total_cnt := l_total_cnt + 1;
            l_acc := can_access_report(l_emp_id, r.report_id, l_eff_com);
            l_rsn := get_access_reason(l_emp_id, r.report_id, l_eff_com);
            IF l_acc = 'Y' THEN l_allow_cnt := l_allow_cnt + 1; END IF;

            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('reportId',   r.report_id);
            APEX_JSON.WRITE('reportName', r.report_name);
            APEX_JSON.WRITE('repTyp',     r.rep_typ);
            APEX_JSON.WRITE('pageNo',     r.page_no);
            APEX_JSON.WRITE('allowed',    l_acc = 'Y');
            APEX_JSON.WRITE('reason',     l_rsn);
            APEX_JSON.CLOSE_OBJECT;
        END LOOP;
        APEX_JSON.CLOSE_ARRAY;

        APEX_JSON.WRITE('allowedCount', l_allow_cnt);
        APEX_JSON.WRITE('totalCount',   l_total_cnt);
        APEX_JSON.CLOSE_OBJECT;
    EXCEPTION
        WHEN OTHERS THEN
            APEX_JSON.OPEN_OBJECT;
            APEX_JSON.WRITE('ok',      FALSE);
            APEX_JSON.WRITE('message', REPLACE(SQLERRM, 'ORA-' || LPAD(ABS(SQLCODE), 5, '0') || ': ', ''));
            APEX_JSON.CLOSE_OBJECT;
    END ajax_simulate_user;

END PKG_REPORT_DASHBOARD;
/
SHOW ERRORS
