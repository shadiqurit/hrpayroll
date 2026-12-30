-- ============================================================================
-- [LEGACY / NOT NEEDED] — Superseded by Modern PL/SQL Dynamic Content Pages
-- Do NOT use this file for modern Report Dashboard setups.
-- Use instead:
--   - Page 1001: page_1001_report_master.sql (+ inline.css, functions.js,
--                on_load.js, ajax_callbacks.sql)
--   - Page 1003: page_1003_report_entry.sql  (+ inline.css, functions.js,
--                on_load.js, ajax_callbacks.sql)
--   - Guide    : PAGE_1001_SETUP.md
-- ============================================================================
-- Oracle APEX Page 1001 - Legacy IR + Form Report Master Setup (Archived)
-- Authorization Scheme: IS_REPORT_ADMIN (pkg_report_dashboard.is_report_admin_bool(:USER_ID))
-- Purpose: Maintain REPORTS catalog, APEX page/URL targets, UI icon/color,
--          and shared parameter mappings (Hidden / Optional / Required).
-- ============================================================================

--------------------------------------------------------------------------------
-- 1. Interactive Report Query: Registered Reports List
--------------------------------------------------------------------------------
SELECT r.report_id,
       r.sl                                               AS sort_order,
       r.report_code,
       r.report_name,
       NVL(r.rep_typ, 'GENERAL')                          AS module_type,
       r.target_type,
       r.page_no,
       r.open_mode,
       CASE
           WHEN UPPER(TRIM(NVL(r.status, 'A'))) IN ('A', 'Y', '1', 'ACTIVE') THEN 'Active'
           ELSE 'Inactive'
       END                                                AS status_label,
       NVL(r.show_in_dashboard, 'Y')                      AS show_in_dashboard,
       NVL(c.name, 'All Companies')                       AS company_scope,
       (SELECT COUNT(*)
          FROM report_group_perm gp
         WHERE gp.report_id = r.report_id
           AND gp.can_view  = 'Y')                        AS permitted_groups,
       (SELECT COUNT(*)
          FROM report_emp_perm ep
         WHERE ep.report_id = r.report_id)                AS emp_overrides,
       (SELECT COUNT(*)
          FROM report_run_log rl
         WHERE rl.report_id = r.report_id
           AND rl.run_at   >= SYSDATE - 30)               AS runs_30d,
       LTRIM(
           CASE WHEN NVL(r.use_single_date,'N') <> 'N' THEN ', Date('   || r.use_single_date || ')' END ||
           CASE WHEN NVL(r.use_year_month, 'N') <> 'N' THEN ', Month('  || r.use_year_month || ')' END ||
           CASE WHEN NVL(r.use_year,       'N') <> 'N' THEN ', Year('   || r.use_year       || ')' END ||
           CASE WHEN NVL(r.use_date_range, 'N') <> 'N' THEN ', Dates('  || r.use_date_range || ')' END ||
           CASE WHEN NVL(r.use_year_range, 'N') <> 'N' THEN ', Years('  || r.use_year_range || ')' END ||
           CASE WHEN NVL(r.use_location,   'N') <> 'N' THEN ', Loc('    || r.use_location   || ')' END ||
           CASE WHEN NVL(r.use_department, 'N') <> 'N' THEN ', Dept('   || r.use_department || ')' END ||
           CASE WHEN NVL(r.use_employee,   'N') <> 'N' THEN ', Emp('    || r.use_employee   || ')' END ||
           CASE WHEN NVL(r.use_category,   'N') <> 'N' THEN ', Cat('    || r.use_category   || ')' END,
           ', '
       )                                                  AS configured_filters
  FROM reports r
  LEFT JOIN company c ON c.id = r.com_id
 ORDER BY NVL(r.sl, 9999), r.report_name;

--------------------------------------------------------------------------------
-- 2. Shared LOV Queries for Page 1001 Form Items
--------------------------------------------------------------------------------

-- LOV: Company Scope (Display Null Value = Yes, Null Display = 'All Companies')
SELECT name AS d, id AS r
  FROM company
 ORDER BY name;

-- Static LOV: STATUS
--   Active   -> A
--   Inactive -> I

-- Static LOV: REP_TYP (Report Category / Module)
--   Attendance -> ATTENDANCE
--   Leave      -> LEAVE
--   Payroll    -> PAYROLL
--   HR         -> HR
--   Letter     -> LETTER
--   General    -> GENERAL

-- Static LOV: TARGET_TYPE
--   Oracle APEX Page       -> APEX_PAGE
--   External / Jasper URL  -> EXTERNAL_URL

-- Static LOV: OPEN_MODE
--   Inline Preview Modal   -> PREVIEW
--   Open in New Tab        -> NEW_TAB
--   Open in Same Tab       -> SAME_TAB

-- Static LOV: USE_* (Shared Parameter Visibility)
--   Hidden   -> N
--   Optional -> O
--   Required -> R

-- Static LOV: BADGE_COLOR
--   Blue    -> blue
--   Emerald -> emerald
--   Cyan    -> cyan
--   Amber   -> amber
--   Violet  -> violet
--   Rose    -> rose
--   Slate   -> slate

--------------------------------------------------------------------------------
-- 3. Before-Submit Audit Process (Set ENT_BY / UPD_BY automatically)
--------------------------------------------------------------------------------
BEGIN
    IF :P1001_REPORT_ID IS NULL THEN
        :P1001_ENT_BY   := TO_NUMBER(:USER_ID);
        :P1001_ENT_DATE := SYSDATE;
    ELSE
        :P1001_UPD_BY   := TO_NUMBER(:USER_ID);
        :P1001_UPD_DATE := SYSDATE;
    END IF;
END;
/
