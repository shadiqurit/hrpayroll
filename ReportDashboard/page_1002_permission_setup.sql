-- ============================================================================
-- [LEGACY / NOT NEEDED] — Superseded by Modern PL/SQL Dynamic Content Page 1002
-- Do NOT use this file for modern Report Dashboard setups.
-- Use instead:
--   - Page 1002: page_1002_permission_manager.sql (+ inline.css, functions.js,
--                on_load.js, ajax_callbacks.sql)
--   - Guide    : PAGE_1002_SETUP.md
-- ============================================================================
-- Oracle APEX Page 1002 - Legacy Tabbed Permission Manager Setup (Archived)
-- Authorization Scheme: IS_REPORT_ADMIN (pkg_report_dashboard.is_report_admin_bool(:USER_ID))
-- Recommended Layout: Region Display Selector (4 Tabs)
--   Tab 1: User Group Permissions (Bulk Assign + Copy Group)
--   Tab 2: Employee-Wise Overrides (Allow / Deny + Optional Validity Dates)
--   Tab 3: Dashboard Visibility Control (Show / Hide Dashboard by Group or Employee)
--   Tab 4: Effective Permission Simulator (Verify any employee's exact access)
-- ============================================================================

-- ============================================================================
-- TAB 1: USER GROUP REPORT PERMISSIONS
-- Page Items:
--   P1002_USER_GRP_ID    (Select List - Required)
--   P1002_GRP_COM_ID     (Select List - Optional, Null Display: 'All Companies')
--   P1002_GRP_REPORT_IDS (Shuttle or Checkbox Group - Multi-select)
--   P1002_COPY_FROM_GRP  (Select List - Optional, for Copy Group utility)
-- ============================================================================

-- LOV: P1002_USER_GRP_ID (Exclude Super Admin = 1 since Super Admin always has full access)
SELECT group_name || CASE WHEN id = 1 THEN ' (Full Access Built-In)' END AS d,
       id AS r
  FROM user_group
 WHERE id <> 1
 ORDER BY id;

-- LOV: P1002_GRP_COM_ID
SELECT name AS d, id AS r
  FROM company
 ORDER BY name;

-- LOV: P1002_GRP_REPORT_IDS (Shuttle / Checkbox Group)
SELECT '[' || NVL(rep_typ, 'GENERAL') || '] ' || report_name
       || CASE WHEN page_no IS NOT NULL THEN ' (P' || page_no || ')' END AS d,
       report_id AS r
  FROM v_report_catalog
 WHERE is_active = 'Y'
   AND (:P1002_GRP_COM_ID IS NULL OR com_id IS NULL OR com_id = TO_NUMBER(:P1002_GRP_COM_ID))
 ORDER BY sl, report_name;

-- Dynamic Action (On Change of P1002_USER_GRP_ID or P1002_GRP_COM_ID)
-- Action: Set Value -> PL/SQL Function Body -> Affected Element: P1002_GRP_REPORT_IDS
-- Items to Submit: P1002_USER_GRP_ID, P1002_GRP_COM_ID
DECLARE
    l_list VARCHAR2(4000);
BEGIN
    IF :P1002_USER_GRP_ID IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT LISTAGG(gp.report_id, ':') WITHIN GROUP (ORDER BY gp.report_id)
      INTO l_list
      FROM report_group_perm gp
     WHERE gp.user_grp_id    = TO_NUMBER(:P1002_USER_GRP_ID)
       AND gp.can_view       = 'Y'
       AND NVL(gp.com_id,-1) = NVL(TO_NUMBER(:P1002_GRP_COM_ID), -1);

    RETURN l_list;
END;
/

-- Process: SAVE_GROUP_PERMS (When Button Pressed = BTN_SAVE_GRP_PERM)
BEGIN
    IF :P1002_USER_GRP_ID IS NULL THEN
        RAISE_APPLICATION_ERROR(-20410, 'Please select a User Group.');
    END IF;

    pkg_report_dashboard.bulk_set_group_perms(
        p_user_grp_id    => TO_NUMBER(:P1002_USER_GRP_ID),
        p_report_ids_str => :P1002_GRP_REPORT_IDS,
        p_com_id         => CASE WHEN TRIM(:P1002_GRP_COM_ID) IS NOT NULL THEN TO_NUMBER(:P1002_GRP_COM_ID) END,
        p_actor_id       => TO_NUMBER(:USER_ID)
    );
END;
/

-- Process: COPY_GROUP_PERMS (When Button Pressed = BTN_COPY_GRP_PERM)
BEGIN
    pkg_report_dashboard.copy_group_perms(
        p_from_grp_id => TO_NUMBER(:P1002_COPY_FROM_GRP),
        p_to_grp_id   => TO_NUMBER(:P1002_USER_GRP_ID),
        p_com_id      => CASE WHEN TRIM(:P1002_GRP_COM_ID) IS NOT NULL THEN TO_NUMBER(:P1002_GRP_COM_ID) END,
        p_actor_id    => TO_NUMBER(:USER_ID)
    );
END;
/

-- Interactive Report: Group Permission Summary Matrix
SELECT ug.id                                              AS group_id,
       ug.group_name,
       CASE
           WHEN ug.id = 1 THEN 'ALL (Super Admin)'
           ELSE TO_CHAR(COUNT(CASE WHEN gp.can_view = 'Y' THEN 1 END))
       END                                                AS permitted_reports,
       (SELECT COUNT(*) FROM employees e WHERE e.user_grp = ug.id AND NVL(e.status, 1) = 1) AS active_users,
       NVL((SELECT MAX(d.access_mode)
              FROM report_dashboard_access d
             WHERE d.scope_type  = 'GROUP'
               AND d.user_grp_id = ug.id
               AND d.com_id IS NULL), 'AUTO')             AS dashboard_rule
  FROM user_group ug
  LEFT JOIN report_group_perm gp ON gp.user_grp_id = ug.id
 GROUP BY ug.id, ug.group_name
 ORDER BY ug.id;


-- ============================================================================
-- TAB 2: EMPLOYEE-WISE REPORT PERMISSION OVERRIDES (ALLOW / DENY)
-- Page Items:
--   P1002_EMP_ID          (Popup LOV - Required)
--   P1002_EMP_REPORT_ID   (Select List - Required)
--   P1002_EMP_COM_ID      (Select List - Optional, Null = All Companies)
--   P1002_EMP_ACCESS_MODE (Select List: ALLOW / DENY)
--   P1002_EMP_CAN_EXPORT  (Switch: Y / N)
--   P1002_EMP_VALID_FROM  (Date Picker - Optional)
--   P1002_EMP_VALID_TO    (Date Picker - Optional)
--   P1002_EMP_REMARKS     (Text Field - Optional)
-- ============================================================================

-- LOV: P1002_EMP_ID
SELECT TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name)
       || ' [' || NVL(ug.group_name, 'Default') || ']' AS d,
       e.id AS r
  FROM employees e
  LEFT JOIN user_group ug ON ug.id = e.user_grp
 WHERE NVL(e.status, 1) = 1
   AND (:G_COM_ID IS NULL OR e.com_id = TO_NUMBER(:G_COM_ID) OR pkg_report_dashboard.is_report_admin(:USER_ID) = 'Y')
 ORDER BY e.emp_id;

-- Process: SAVE_EMP_PERM (When Button Pressed = BTN_SAVE_EMP_PERM)
BEGIN
    pkg_report_dashboard.set_emp_perm(
        p_emp_id      => TO_NUMBER(:P1002_EMP_ID),
        p_report_id   => TO_NUMBER(:P1002_EMP_REPORT_ID),
        p_com_id      => CASE WHEN TRIM(:P1002_EMP_COM_ID) IS NOT NULL THEN TO_NUMBER(:P1002_EMP_COM_ID) END,
        p_access_mode => :P1002_EMP_ACCESS_MODE,
        p_can_export  => NVL(:P1002_EMP_CAN_EXPORT, 'Y'),
        p_valid_from  => CASE WHEN TRIM(:P1002_EMP_VALID_FROM) IS NOT NULL THEN TO_DATE(:P1002_EMP_VALID_FROM, 'DD-MON-YYYY') END,
        p_valid_to    => CASE WHEN TRIM(:P1002_EMP_VALID_TO)   IS NOT NULL THEN TO_DATE(:P1002_EMP_VALID_TO,   'DD-MON-YYYY') END,
        p_remarks     => :P1002_EMP_REMARKS,
        p_actor_id    => TO_NUMBER(:USER_ID)
    );
END;
/

-- Interactive Report: Active & Scheduled Employee Overrides
SELECT ep.perm_id,
       e.emp_id                                            AS emp_code,
       TRIM(e.f_name || ' ' || e.l_name)                   AS employee_name,
       NVL(ug.group_name, 'Default')                       AS user_group,
       r.report_name,
       NVL(r.rep_typ, 'GENERAL')                           AS module_type,
       NVL(c.name, 'All Companies')                        AS company_scope,
       ep.access_mode,
       ep.can_export,
       TO_CHAR(ep.valid_from, 'DD-MON-YYYY')               AS valid_from,
       TO_CHAR(ep.valid_to,   'DD-MON-YYYY')               AS valid_to,
       CASE
           WHEN ep.valid_to   IS NOT NULL AND TRUNC(SYSDATE) > TRUNC(ep.valid_to)   THEN 'Expired'
           WHEN ep.valid_from IS NOT NULL AND TRUNC(SYSDATE) < TRUNC(ep.valid_from) THEN 'Scheduled'
           ELSE 'Active'
       END                                                 AS validity_status,
       ep.remarks,
       TO_CHAR(NVL(ep.upd_date, ep.ent_date), 'DD-MON-YYYY HH24:MI') AS updated_at
  FROM report_emp_perm ep
  JOIN employees e  ON e.id = ep.emp_id
  JOIN reports r    ON r.report_id = ep.report_id
  LEFT JOIN user_group ug ON ug.id = e.user_grp
  LEFT JOIN company c     ON c.id  = ep.com_id
 ORDER BY NVL(ep.upd_date, ep.ent_date) DESC;

-- Delete Action Process (when clicking Delete link passing P1002_DEL_EMP_PERM_ID)
BEGIN
    IF :P1002_DEL_EMP_PERM_ID IS NOT NULL THEN
        pkg_report_dashboard.remove_emp_perm(TO_NUMBER(:P1002_DEL_EMP_PERM_ID));
    END IF;
END;
/


-- ============================================================================
-- TAB 3: DASHBOARD VISIBILITY CONTROL (GROUP / EMPLOYEE ALLOW OR DENY)
-- Page Items:
--   P1002_DASH_SCOPE       (Radio Group: GROUP / EMPLOYEE)
--   P1002_DASH_GRP_ID      (Select List - Shown when P1002_DASH_SCOPE = 'GROUP')
--   P1002_DASH_EMP_ID      (Popup LOV   - Shown when P1002_DASH_SCOPE = 'EMPLOYEE')
--   P1002_DASH_COM_ID      (Select List - Optional, Null = All Companies)
--   P1002_DASH_ACCESS_MODE (Select List: ALLOW / DENY)
--   P1002_DASH_REMARKS     (Text Field - Optional)
-- ============================================================================

-- Process: SAVE_DASHBOARD_ACCESS (When Button Pressed = BTN_SAVE_DASH_RULE)
BEGIN
    pkg_report_dashboard.set_dashboard_access(
        p_scope_type  => :P1002_DASH_SCOPE,
        p_user_grp_id => CASE WHEN :P1002_DASH_SCOPE = 'GROUP'    THEN TO_NUMBER(:P1002_DASH_GRP_ID) END,
        p_emp_id      => CASE WHEN :P1002_DASH_SCOPE = 'EMPLOYEE' THEN TO_NUMBER(:P1002_DASH_EMP_ID) END,
        p_com_id      => CASE WHEN TRIM(:P1002_DASH_COM_ID) IS NOT NULL THEN TO_NUMBER(:P1002_DASH_COM_ID) END,
        p_access_mode => :P1002_DASH_ACCESS_MODE,
        p_remarks     => :P1002_DASH_REMARKS,
        p_actor_id    => TO_NUMBER(:USER_ID)
    );
END;
/

-- Interactive Report: Explicit Dashboard Access Rules
SELECT d.access_id,
       d.scope_type,
       CASE
           WHEN d.scope_type = 'GROUP'    THEN ug.group_name
           WHEN d.scope_type = 'EMPLOYEE' THEN TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name)
       END                                                 AS target_name,
       NVL(c.name, 'All Companies')                        AS company_scope,
       d.access_mode,
       d.remarks,
       TO_CHAR(NVL(d.upd_date, d.ent_date), 'DD-MON-YYYY HH24:MI') AS updated_at
  FROM report_dashboard_access d
  LEFT JOIN user_group ug ON ug.id = d.user_grp_id
  LEFT JOIN employees e   ON e.id  = d.emp_id
  LEFT JOIN company c     ON c.id  = d.com_id
 ORDER BY d.scope_type, d.access_id DESC;


-- ============================================================================
-- TAB 4: EFFECTIVE PERMISSION SIMULATOR (ADMIN AUDIT TOOL)
-- Page Items:
--   P1002_SIM_EMP_ID (Popup LOV - Select any employee to inspect)
--   P1002_SIM_COM_ID (Select List - Optional; defaults to employee's own COM_ID)
-- ============================================================================

-- Classic Report 1: Dashboard Access Check for Selected Employee
SELECT TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name)       AS employee,
       NVL(ug.group_name, 'Default')                                      AS user_group,
       NVL(c.name, 'Default')                                             AS evaluated_company,
       CASE pkg_report_dashboard.can_show_dashboard(e.id, NVL(TO_NUMBER(:P1002_SIM_COM_ID), e.com_id))
            WHEN 'Y' THEN 'ALLOWED' ELSE 'DENIED'
       END                                                                AS dashboard_access,
       pkg_report_dashboard.get_dashboard_reason(e.id, NVL(TO_NUMBER(:P1002_SIM_COM_ID), e.com_id)) AS reason_code
  FROM employees e
  LEFT JOIN user_group ug ON ug.id = e.user_grp
  LEFT JOIN company c     ON c.id  = NVL(TO_NUMBER(:P1002_SIM_COM_ID), e.com_id)
 WHERE e.id = TO_NUMBER(:P1002_SIM_EMP_ID);

-- Interactive Report 2: Report-by-Report Effective Permission Breakdown
SELECT rc.sl                                                              AS sort_order,
       rc.rep_typ                                                         AS module_type,
       rc.report_name,
       rc.page_no,
       CASE pkg_report_dashboard.can_access_report(
                TO_NUMBER(:P1002_SIM_EMP_ID),
                rc.report_id,
                TO_NUMBER(:P1002_SIM_COM_ID)
            )
            WHEN 'Y' THEN 'ALLOWED' ELSE 'DENIED'
       END                                                                AS effective_access,
       pkg_report_dashboard.get_access_reason(
           TO_NUMBER(:P1002_SIM_EMP_ID),
           rc.report_id,
           TO_NUMBER(:P1002_SIM_COM_ID)
       )                                                                  AS reason_code
  FROM v_report_catalog rc
 WHERE rc.is_active = 'Y'
   AND :P1002_SIM_EMP_ID IS NOT NULL
 ORDER BY rc.sl, rc.report_name;
