-- ============================================================================
-- Oracle APEX Page 1001 - Modern Report Master Setup
-- Region Type : PL/SQL Dynamic Content (HTML markup only; < 16 KB)
-- Title       : Report Master Setup
-- Template    : Blank with Attributes
-- Authorization Scheme: IS_REPORT_ADMIN
-- ============================================================================
-- Companion Page-Level Files (paste into Page 1001 attributes):
--   1. CSS -> Inline                                    : page_1001_inline.css
--   2. JavaScript -> Function and Global Variable Decl. : page_1001_functions.js
--   3. JavaScript -> Execute when Page Loads            : page_1001_on_load.js
--   4. Processing -> Ajax Callback (3 processes)        : page_1001_ajax_callbacks.sql
-- ============================================================================
DECLARE
    l_user_id       NUMBER := CASE WHEN TRIM(:USER_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:USER_ID)) END;
    l_is_admin      VARCHAR2(1);
    l_total_cnt     PLS_INTEGER := 0;
    l_active_cnt    PLS_INTEGER := 0;
    l_inactive_cnt  PLS_INTEGER := 0;
    l_runs_30d      PLS_INTEGER := 0;

    l_url_dash      VARCHAR2(1000);
    l_url_perm      VARCHAR2(1000);
    l_url_new       VARCHAR2(1000);

    TYPE t_mod_rec IS RECORD (mod_code VARCHAR2(40), mod_name VARCHAR2(100), mod_cnt PLS_INTEGER);
    TYPE t_mod_tab IS TABLE OF t_mod_rec INDEX BY PLS_INTEGER;
    l_mods t_mod_tab;

    FUNCTION h(p_txt IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN APEX_ESCAPE.HTML(NVL(p_txt, ''));
    END h;

    FUNCTION ha(p_txt IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN APEX_ESCAPE.HTML_ATTRIBUTE(NVL(p_txt, ''));
    END ha;

    PROCEDURE p(p_line IN VARCHAR2) IS
    BEGIN
        HTP.P(p_line);
    END p;

    FUNCTION param_chip(p_flag IN VARCHAR2, p_label IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        IF p_flag = 'R' THEN
            RETURN '<span class="rm-chip is-req">' || h(p_label) || ' *</span>';
        ELSIF p_flag = 'O' THEN
            RETURN '<span class="rm-chip">' || h(p_label) || '</span>';
        END IF;
        RETURN '';
    END param_chip;
BEGIN
    l_is_admin := pkg_report_dashboard.is_report_admin(l_user_id);

    p('<div class="rm-shell" id="rmShell">');

    IF l_is_admin <> 'Y' THEN
        p('<div class="rm-empty">');
        p('  <span class="fa fa-lock"></span>');
        p('  <h3>Administrator Access Required</h3>');
        p('  <p>Only Report Administrators (Super Admin, IT Officer, Admin) can manage the Report Master.</p>');
        p('</div></div>');
        RETURN;
    END IF;

    -- Summary KPIs & module counts
    FOR m IN (
        SELECT rc.rep_typ,
               MAX(rc.module_name) AS module_name,
               COUNT(*) AS cnt,
               SUM(CASE WHEN rc.is_active = 'Y' THEN 1 ELSE 0 END) AS act_cnt
          FROM v_report_catalog rc
         GROUP BY rc.rep_typ
         ORDER BY MAX(rc.module_name)
    ) LOOP
        l_mods(l_mods.COUNT + 1).mod_code := m.rep_typ;
        l_mods(l_mods.COUNT).mod_name     := m.module_name;
        l_mods(l_mods.COUNT).mod_cnt      := m.cnt;
        l_total_cnt    := l_total_cnt + m.cnt;
        l_active_cnt   := l_active_cnt + m.act_cnt;
        l_inactive_cnt := l_inactive_cnt + (m.cnt - m.act_cnt);
    END LOOP;

    SELECT COUNT(*)
      INTO l_runs_30d
      FROM report_run_log
     WHERE run_at >= SYSDATE - 30;

    l_url_dash := APEX_PAGE.GET_URL(p_page => 1000);
    l_url_perm := APEX_PAGE.GET_URL(p_page => 1002);
    l_url_new  := APEX_PAGE.GET_URL(p_page => 1003, p_clear_cache => '1003');

    --------------------------------------------------------------------------
    -- 1. Hero Header
    --------------------------------------------------------------------------
    p('<div class="rm-hero">');
    p('  <div>');
    p('    <h1 class="rm-hero-title"><span class="fa fa-sliders"></span> Report Master Setup</h1>');
    p('    <p class="rm-hero-sub">Create reports, map APEX page parameters, configure icons, and toggle live dashboard visibility.</p>');
    p('  </div>');
    p('  <div class="rm-hero-right">');
    p('    <div class="rm-kpi"><div class="rm-kpi-num" id="rmKpiTotal">' || l_total_cnt || '</div><div class="rm-kpi-lbl">Total</div></div>');
    p('    <div class="rm-kpi"><div class="rm-kpi-num" id="rmKpiActive">' || l_active_cnt || '</div><div class="rm-kpi-lbl">Active</div></div>');
    p('    <div class="rm-kpi"><div class="rm-kpi-num" id="rmKpiInactive">' || l_inactive_cnt || '</div><div class="rm-kpi-lbl">Inactive</div></div>');
    p('    <div class="rm-kpi"><div class="rm-kpi-num">' || l_runs_30d || '</div><div class="rm-kpi-lbl">Runs (30d)</div></div>');
    p('    <a class="rm-btn rm-btn-ghost-light" href="' || ha(l_url_dash) || '"><span class="fa fa-arrow-left"></span> Dashboard</a>');
    p('    <a class="rm-btn rm-btn-ghost-light" href="' || ha(l_url_perm) || '"><span class="fa fa-key"></span> Permissions</a>');
    p('    <a class="rm-btn rm-btn-cta" href="' || ha(l_url_new) || '"><span class="fa fa-plus"></span> New Report</a>');
    p('  </div>');
    p('</div>');

    --------------------------------------------------------------------------
    -- 2. Search, Status & Module Filter Bar
    --------------------------------------------------------------------------
    p('<div class="rm-toolbar">');
    p('  <div class="rm-search-wrap">');
    p('    <span class="fa fa-search"></span>');
    p('    <input type="text" id="rmSearch" class="rm-search" placeholder="Search by name, code, page no, or module... (Press /)" autocomplete="off">');
    p('  </div>');
    p('  <div class="rm-status-seg" id="rmStatusSeg">');
    p('    <button type="button" class="rm-seg-btn is-active" data-status="ALL">All</button>');
    p('    <button type="button" class="rm-seg-btn" data-status="A">Active</button>');
    p('    <button type="button" class="rm-seg-btn" data-status="I">Inactive</button>');
    p('  </div>');
    p('  <div class="rm-pills" id="rmModPills">');
    p('    <button type="button" class="rm-pill is-active" data-mod="ALL">All Modules <span class="rm-pill-cnt">' || l_total_cnt || '</span></button>');
    FOR i IN 1 .. l_mods.COUNT LOOP
        p('    <button type="button" class="rm-pill" data-mod="' || ha(l_mods(i).mod_code) || '">' || h(l_mods(i).mod_name) || ' <span class="rm-pill-cnt">' || l_mods(i).mod_cnt || '</span></button>');
    END LOOP;
    p('  </div>');
    p('</div>');

    --------------------------------------------------------------------------
    -- 3. Report Catalog List
    --------------------------------------------------------------------------
    p('<div class="rm-list" id="rmList">');

    FOR r IN (
        SELECT rc.*,
               NVL(c.name, 'All Companies') AS com_name,
               (SELECT COUNT(*) FROM report_group_perm gp WHERE gp.report_id = rc.report_id AND gp.can_view = 'Y') AS grp_cnt,
               (SELECT COUNT(*) FROM report_emp_perm ep WHERE ep.report_id = rc.report_id) AS emp_ovr_cnt,
               (SELECT COUNT(*) FROM report_run_log rl WHERE rl.report_id = rc.report_id AND rl.run_at >= SYSDATE - 30) AS run_cnt
          FROM v_report_catalog rc
          LEFT JOIN company c ON c.id = rc.com_id
         ORDER BY rc.sl, rc.report_name
    ) LOOP
        DECLARE
            l_edit_url  VARCHAR2(1000) := APEX_PAGE.GET_URL(
                p_page        => 1003,
                p_clear_cache => '1003',
                p_items       => 'P1003_REPORT_ID',
                p_values      => TO_CHAR(r.report_id)
            );
            l_chips     VARCHAR2(2000);
            l_blob      VARCHAR2(1200) := LOWER(r.report_name || ' ' || r.report_code || ' ' || r.rep_typ || ' ' || r.page_no || ' ' || r.description);
            l_st_code   VARCHAR2(1)    := CASE WHEN r.is_active = 'Y' THEN 'A' ELSE 'I' END;
        BEGIN
            l_chips := param_chip(r.use_single_date, 'Date')
                    || param_chip(r.use_year_month,  'Month')
                    || param_chip(r.use_year,        'Year')
                    || param_chip(r.use_date_range,  'Date Range')
                    || param_chip(r.use_year_range,  'Year Range')
                    || param_chip(r.use_location,    'Location')
                    || param_chip(r.use_department,  'Department')
                    || param_chip(r.use_employee,    'Employee')
                    || param_chip(r.use_category,    'Category');

            p('  <div class="rm-row' || CASE WHEN l_st_code = 'I' THEN ' is-inactive' END || '"'
              || ' data-id="'     || r.report_id || '"'
              || ' data-name="'   || ha(r.report_name) || '"'
              || ' data-mod="'    || ha(r.rep_typ) || '"'
              || ' data-status="' || l_st_code || '"'
              || ' data-search="' || ha(l_blob) || '">');

            p('    <div class="rm-row-main">');
            p('      <div class="rm-icon rm-c-' || ha(LOWER(r.badge_color)) || '"><span class="fa ' || ha(r.icon_class) || '"></span></div>');
            p('      <div class="rm-info">');
            p('        <div class="rm-title-line">');
            p('          <span class="rm-sl">#' || r.sl || '</span>');
            p('          <a class="rm-title" href="' || ha(l_edit_url) || '">' || h(r.report_name) || '</a>');
            IF r.report_code IS NOT NULL THEN
                p('          <span class="rm-code">' || h(r.report_code) || '</span>');
            END IF;
            p('          <span class="rm-badge rm-b-mod">' || h(r.rep_typ) || '</span>');
            p('          <span class="rm-badge rm-b-target">' || CASE WHEN r.target_type = 'APEX_PAGE' THEN 'Page ' || NVL(TO_CHAR(r.page_no), '-') ELSE 'External URL' END || '</span>');
            p('          <span class="rm-badge rm-b-mode">' || h(INITCAP(REPLACE(r.open_mode, '_', ' '))) || '</span>');
            IF r.com_id IS NOT NULL THEN
                p('          <span class="rm-badge rm-b-com">' || h(r.com_name) || '</span>');
            END IF;
            p('        </div>');
            p('        <div class="rm-desc">' || h(NVL(r.description, 'No description set.')) || '</div>');
            p('        <div class="rm-chips">');
            IF l_chips IS NOT NULL THEN
                p('          ' || l_chips);
            ELSE
                p('          <span class="rm-chip is-muted">No shared filters (uses target page filters)</span>');
            END IF;
            p('        </div>');
            p('      </div>');
            p('    </div>');

            p('    <div class="rm-row-side">');
            p('      <div class="rm-stats">');
            p('        <div class="rm-stat"><span class="rm-stat-v">' || r.grp_cnt || '</span><span class="rm-stat-l">Groups</span></div>');
            p('        <div class="rm-stat"><span class="rm-stat-v">' || r.emp_ovr_cnt || '</span><span class="rm-stat-l">Overrides</span></div>');
            p('        <div class="rm-stat"><span class="rm-stat-v">' || r.run_cnt || '</span><span class="rm-stat-l">30d Runs</span></div>');
            p('      </div>');
            p('      <div class="rm-actions">');
            p('        <label class="rm-switch" title="Toggle Active / Inactive">');
            p('          <input type="checkbox" class="rm-toggle-cb" data-id="' || r.report_id || '"' || CASE WHEN l_st_code = 'A' THEN ' checked' END || '>');
            p('          <span class="rm-slider"></span>');
            p('          <span class="rm-switch-lbl">' || CASE WHEN l_st_code = 'A' THEN 'Active' ELSE 'Inactive' END || '</span>');
            p('        </label>');
            p('        <a class="rm-act-btn is-edit" href="' || ha(l_edit_url) || '" title="Edit Report &amp; Parameters"><span class="fa fa-pencil"></span> Edit</a>');
            p('        <button type="button" class="rm-act-btn is-dup" data-dup-id="' || r.report_id || '" title="Duplicate as Draft"><span class="fa fa-copy"></span></button>');
            p('        <button type="button" class="rm-act-btn is-del" data-del-id="' || r.report_id || '" data-del-name="' || ha(r.report_name) || '" title="Delete Report"><span class="fa fa-trash-o"></span></button>');
            p('      </div>');
            p('    </div>');

            p('  </div>');
        END;
    END LOOP;

    p('</div>');

    p('<div class="rm-empty" id="rmNoMatch" style="display:none;">');
    p('  <span class="fa fa-search"></span>');
    p('  <h3>No Matching Reports</h3>');
    p('  <p>Adjust your search keyword, status, or module filter, or click <strong>+ New Report</strong> to create one.</p>');
    p('</div>');

    --------------------------------------------------------------------------
    -- 4. Delete Confirmation Modal & Toast Container
    --------------------------------------------------------------------------
    p(q'[
<div class="rm-modal-bg" id="rmDelModal" role="dialog" aria-modal="true">
  <div class="rm-modal">
    <div class="rm-modal-icon"><span class="fa fa-exclamation-triangle"></span></div>
    <h3>Delete Report?</h3>
    <p id="rmDelMsg">Are you sure you want to delete this report? Linked group/employee permissions will also be removed.</p>
    <div class="rm-modal-btns">
      <button type="button" class="rm-mbtn is-cancel" id="rmDelCancel">Cancel</button>
      <button type="button" class="rm-mbtn is-danger" id="rmDelConfirm"><span class="fa fa-trash-o"></span> Delete</button>
    </div>
  </div>
</div>
<div class="rm-toast" id="rmToast"></div>
</div>
]');
END;
/
