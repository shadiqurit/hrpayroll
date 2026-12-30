-- ============================================================================
-- Oracle APEX Page 1003 - Modern Report Entry & Parameter Builder
-- Region Type : PL/SQL Dynamic Content (HTML markup only; < 24 KB)
-- Title       : Report Builder
-- Template    : Blank with Attributes
-- Authorization Scheme: IS_REPORT_ADMIN
-- ============================================================================
-- Required Page Item on Page 1003:
--   P1003_REPORT_ID  (Hidden; Value Protected = No)
--
-- Companion Page-Level Files (paste into Page 1003 attributes):
--   1. CSS -> Inline                                    : page_1003_inline.css
--   2. JavaScript -> Function and Global Variable Decl. : page_1003_functions.js
--   3. JavaScript -> Execute when Page Loads            : page_1003_on_load.js
--   4. Processing -> Ajax Callback (2 processes)        : page_1003_ajax_callbacks.sql
-- ============================================================================
DECLARE
    l_user_id   NUMBER := CASE WHEN TRIM(:USER_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:USER_ID)) END;
    l_rep_id    NUMBER := CASE WHEN TRIM(:P1003_REPORT_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:P1003_REPORT_ID)) END;
    l_is_admin    VARCHAR2(1);
    l_is_edit     BOOLEAN     := FALSE;
    l_edit_yn     VARCHAR2(1) := 'N';
    l_edit_com_id NUMBER;

    l_rec       reports%ROWTYPE;
    l_next_sl   NUMBER := 100;
    l_url_list  VARCHAR2(1000);
    l_url_new   VARCHAR2(1000);
    l_url_dash  VARCHAR2(1000);
    l_url_perm  VARCHAR2(1000);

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

    PROCEDURE render_param_row(
        p_key      IN VARCHAR2,
        p_title    IN VARCHAR2,
        p_hint     IN VARCHAR2,
        p_use_val  IN VARCHAR2,
        p_item1_id IN VARCHAR2,
        p_item1_v  IN VARCHAR2,
        p_item1_ph IN VARCHAR2,
        p_item2_id IN VARCHAR2 DEFAULT NULL,
        p_item2_v  IN VARCHAR2 DEFAULT NULL,
        p_item2_ph IN VARCHAR2 DEFAULT NULL
    ) IS
        l_u VARCHAR2(1) := CASE WHEN UPPER(NVL(p_use_val, 'N')) IN ('O', 'R') THEN UPPER(p_use_val) ELSE 'N' END;
    BEGIN
        p('      <div class="re-prow' || CASE WHEN l_u <> 'N' THEN ' is-on' END || '" data-pkey="' || p_key || '" data-mode="' || l_u || '">');
        p('        <div class="re-prow-head">');
        p('          <div>');
        p('            <div class="re-prow-title">' || h(p_title) || '</div>');
        p('            <div class="re-prow-hint">' || h(p_hint) || '</div>');
        p('          </div>');
        p('          <div class="re-seg3" data-target="' || p_key || '">');
        p('            <button type="button" class="re-s3' || CASE WHEN l_u = 'N' THEN ' is-active' END || '" data-val="N">Hidden</button>');
        p('            <button type="button" class="re-s3' || CASE WHEN l_u = 'O' THEN ' is-active' END || '" data-val="O">Optional</button>');
        p('            <button type="button" class="re-s3 is-req-opt' || CASE WHEN l_u = 'R' THEN ' is-active' END || '" data-val="R">Required</button>');
        p('          </div>');
        p('        </div>');
        p('        <div class="re-prow-items' || CASE WHEN l_u = 'N' THEN ' is-hidden' END || '">');
        IF p_item2_id IS NOT NULL THEN
            p('          <div class="re-grid-2">');
            p('            <div><label class="re-mini-lbl">From Item Name</label><input type="text" id="' || p_item1_id || '" class="re-input re-mono" value="' || ha(p_item1_v) || '" placeholder="' || ha(p_item1_ph) || '"></div>');
            p('            <div><label class="re-mini-lbl">To Item Name</label><input type="text" id="' || p_item2_id || '" class="re-input re-mono" value="' || ha(p_item2_v) || '" placeholder="' || ha(p_item2_ph) || '"></div>');
            p('          </div>');
        ELSE
            p('          <div><label class="re-mini-lbl">Target APEX Item Name</label><input type="text" id="' || p_item1_id || '" class="re-input re-mono" value="' || ha(p_item1_v) || '" placeholder="' || ha(p_item1_ph) || '"></div>');
        END IF;
        p('        </div>');
        p('      </div>');
    END render_param_row;
BEGIN
    l_is_admin := pkg_report_dashboard.is_report_admin(l_user_id);

    p('<div class="re-shell" id="reShell">');

    IF l_is_admin <> 'Y' THEN
        p('<div class="re-empty"><span class="fa fa-lock"></span><h3>Administrator Access Required</h3><p>Only Report Administrators can create or edit reports.</p></div></div>');
        RETURN;
    END IF;

    -- Load existing report or initialize defaults
    IF l_rep_id IS NOT NULL THEN
        BEGIN
            SELECT * INTO l_rec FROM reports WHERE report_id = l_rep_id;
            l_is_edit     := TRUE;
            l_edit_yn     := 'Y';
            l_edit_com_id := l_rec.com_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                l_rep_id := NULL;
        END;
    END IF;

    IF NOT l_is_edit THEN
        SELECT NVL(MAX(sl), 0) + 10 INTO l_next_sl FROM reports;
        l_rec.rep_typ           := 'ATTENDANCE';
        l_rec.sl                := l_next_sl;
        l_rec.status            := 'A';
        l_rec.show_in_dashboard := 'Y';
        l_rec.icon_class        := 'fa-file-text-o';
        l_rec.badge_color       := 'blue';
        l_rec.target_type       := 'APEX_PAGE';
        l_rec.open_mode         := 'PREVIEW';
        l_rec.use_single_date   := 'N';
        l_rec.use_year_month    := 'N';
        l_rec.use_year          := 'N';
        l_rec.use_date_range    := 'N';
        l_rec.use_year_range    := 'N';
        l_rec.use_location      := 'N';
        l_rec.use_department    := 'N';
        l_rec.use_employee      := 'N';
        l_rec.use_category      := 'N';
    ELSE
        l_rec.status            := CASE WHEN UPPER(TRIM(NVL(l_rec.status, 'A'))) IN ('A', 'Y', '1', 'ACTIVE') THEN 'A' ELSE 'I' END;
        l_rec.show_in_dashboard := NVL(l_rec.show_in_dashboard, 'Y');
        l_rec.icon_class        := NVL(l_rec.icon_class, 'fa-file-text-o');
        l_rec.badge_color       := LOWER(NVL(l_rec.badge_color, 'blue'));
        l_rec.target_type       := NVL(l_rec.target_type, 'APEX_PAGE');
        l_rec.open_mode         := NVL(l_rec.open_mode, 'PREVIEW');
        l_rec.rep_typ           := NVL(TRIM(l_rec.rep_typ), 'GENERAL');
    END IF;

    l_url_list := APEX_PAGE.GET_URL(p_page => 1001);
    l_url_new  := APEX_PAGE.GET_URL(p_page => 1003, p_clear_cache => '1003');
    l_url_dash := APEX_PAGE.GET_URL(p_page => 1000);
    l_url_perm := APEX_PAGE.GET_URL(p_page => 1002);

    -- Hidden metadata attributes for JS controller
    p('<input type="hidden" id="reReportId"  value="' || NVL(TO_CHAR(l_rec.report_id), '') || '">');
    p('<input type="hidden" id="reUrlList"   value="' || ha(l_url_list) || '">');
    p('<input type="hidden" id="reUrlNew"    value="' || ha(l_url_new)  || '">');
    p('<input type="hidden" id="reIconVal"   value="' || ha(l_rec.icon_class)  || '">');
    p('<input type="hidden" id="reColorVal"  value="' || ha(l_rec.badge_color) || '">');
    p('<input type="hidden" id="reTargetVal" value="' || ha(l_rec.target_type) || '">');
    p('<input type="hidden" id="reOpenVal"   value="' || ha(l_rec.open_mode)   || '">');

    --------------------------------------------------------------------------
    -- 1. Hero Bar
    --------------------------------------------------------------------------
    p('<div class="re-hero">');
    p('  <div>');
    p('    <div class="re-crumb"><a href="' || ha(l_url_list) || '">Report Master (P1001)</a> &rsaquo; ' || CASE WHEN l_is_edit THEN 'Edit Report #' || l_rec.report_id ELSE 'New Report' END || '</div>');
    p('    <h1 class="re-hero-title"><span class="fa ' || CASE WHEN l_is_edit THEN 'fa-pencil-square-o' ELSE 'fa-plus-circle' END || '"></span> '
           || CASE WHEN l_is_edit THEN 'Edit Report: ' || h(l_rec.report_name) ELSE 'Create New Report' END || '</h1>');
    p('  </div>');
    p('  <div class="re-hero-right">');
    p('    <a class="re-hbtn" href="' || ha(l_url_list) || '"><span class="fa fa-arrow-left"></span> Back to List</a>');
    p('    <a class="re-hbtn" href="' || ha(l_url_dash) || '"><span class="fa fa-bar-chart"></span> Dashboard</a>');
    p('    <a class="re-hbtn" href="' || ha(l_url_perm) || '"><span class="fa fa-key"></span> Permissions</a>');
    p('  </div>');
    p('</div>');

    --------------------------------------------------------------------------
    -- 2. Main 2-Column Studio Grid
    --------------------------------------------------------------------------
    p('<div class="re-workspace">');

    -- LEFT COLUMN: FORM CARDS
    p('  <div class="re-col-main">');

    -- CARD 1: General & Launch Target
    p('    <section class="re-card">');
    p('      <div class="re-card-head">');
    p('        <h2><span class="fa fa-info-circle"></span> 1. General &amp; Launch Target</h2>');
    p('        <div class="re-switches">');
    p('          <label class="re-sw"><input type="checkbox" id="reStatus"' || CASE WHEN l_rec.status = 'A' THEN ' checked' END || '><span class="re-slid"></span><span>Active</span></label>');
    p('          <label class="re-sw"><input type="checkbox" id="reShowDash"' || CASE WHEN l_rec.show_in_dashboard = 'Y' THEN ' checked' END || '><span class="re-slid"></span><span>Show on Dashboard</span></label>');
    p('        </div>');
    p('      </div>');
    p('      <div class="re-card-body">');

    p('        <div class="re-grid-2">');
    p('          <div class="re-field"><label class="re-lbl" for="reName">Report Name <span class="re-req">*</span></label><input type="text" id="reName" class="re-input" maxlength="100" value="' || ha(l_rec.report_name) || '" placeholder="e.g. Attendance Daily Status"></div>');
    p('          <div class="re-field"><label class="re-lbl" for="reCode">Report Code <span class="re-opt">(unique)</span></label><input type="text" id="reCode" class="re-input re-mono" maxlength="40" value="' || ha(l_rec.report_code) || '" placeholder="e.g. ATT_DAILY_STATUS"></div>');
    p('        </div>');

    p('        <div class="re-grid-3">');
    p('          <div class="re-field"><label class="re-lbl" for="reTyp">Module / Category</label><select id="reTyp" class="re-select">');
    DECLARE
        l_cur_typ VARCHAR2(30) := UPPER(TRIM(NVL(l_rec.rep_typ, 'GENERAL')));
    BEGIN
        FOR mod_r IN (
            SELECT UPPER(TRIM(rm.module_code)) AS v,
                   rm.module_name              AS lbl,
                   rm.module_id                AS ord_id
              FROM report_module rm
             WHERE UPPER(TRIM(NVL(rm.status, '1'))) IN ('1', 'A', 'Y', 'ACTIVE')
                OR UPPER(TRIM(rm.module_code)) = l_cur_typ
             ORDER BY rm.module_id, rm.module_name
        ) LOOP
            p('            <option value="' || ha(mod_r.v) || '"' || CASE WHEN l_cur_typ = mod_r.v THEN ' selected' END || '>' || h(mod_r.lbl) || '</option>');
        END LOOP;
    END;
    p('          </select></div>');

    p('          <div class="re-field"><label class="re-lbl" for="reComId">Company Scope</label><select id="reComId" class="re-select">');
    p('            <option value="">All Companies (Global)</option>');
    FOR com_r IN (SELECT id, name FROM company ORDER BY name) LOOP
        p('            <option value="' || com_r.id || '"' || CASE WHEN l_rec.com_id = com_r.id THEN ' selected' END || '>' || h(com_r.name) || '</option>');
    END LOOP;
    p('          </select></div>');

    p('          <div class="re-field"><label class="re-lbl" for="reSl">Sort Order (SL)</label><input type="number" id="reSl" class="re-input" value="' || NVL(TO_CHAR(l_rec.sl), '100') || '"></div>');
    p('        </div>');

    p('        <div class="re-field"><label class="re-lbl" for="reDesc">Description</label><textarea id="reDesc" class="re-textarea" rows="2" maxlength="400" placeholder="Short description shown on the dashboard card...">' || h(l_rec.description) || '</textarea></div>');

    -- Target Type Toggle
    p('        <div class="re-divider"></div>');
    p('        <div class="re-grid-2">');
    p('          <div class="re-field">');
    p('            <label class="re-lbl">Target Type</label>');
    p('            <div class="re-seg2" id="reTargetSeg">');
    p('              <button type="button" class="re-s2' || CASE WHEN l_rec.target_type = 'APEX_PAGE' THEN ' is-active' END || '" data-val="APEX_PAGE"><span class="fa fa-window-maximize"></span> Oracle APEX Page</button>');
    p('              <button type="button" class="re-s2' || CASE WHEN l_rec.target_type = 'EXTERNAL_URL' THEN ' is-active' END || '" data-val="EXTERNAL_URL"><span class="fa fa-globe"></span> External / Jasper URL</button>');
    p('            </div>');
    p('          </div>');
    p('          <div class="re-field">');
    p('            <label class="re-lbl">Default Open Mode</label>');
    p('            <div class="re-seg2" id="reOpenSeg">');
    p('              <button type="button" class="re-s2' || CASE WHEN l_rec.open_mode = 'PREVIEW'  THEN ' is-active' END || '" data-val="PREVIEW">Preview</button>');
    p('              <button type="button" class="re-s2' || CASE WHEN l_rec.open_mode = 'NEW_TAB'  THEN ' is-active' END || '" data-val="NEW_TAB">New Tab</button>');
    p('              <button type="button" class="re-s2' || CASE WHEN l_rec.open_mode = 'SAME_TAB' THEN ' is-active' END || '" data-val="SAME_TAB">Same Tab</button>');
    p('            </div>');
    p('          </div>');
    p('        </div>');

    p('        <div id="reApexBox" class="re-grid-2' || CASE WHEN l_rec.target_type <> 'APEX_PAGE' THEN ' is-hidden' END || '">');
    p('          <div class="re-field"><label class="re-lbl" for="rePageNo">Target APEX Page No <span class="re-req">*</span></label><input type="number" id="rePageNo" class="re-input" value="' || NVL(TO_CHAR(l_rec.page_no), '') || '" placeholder="e.g. 445"></div>');
    p('          <div class="re-field"><label class="re-lbl" for="reExtraReq">Extra APEX Request <span class="re-opt">(optional)</span></label><input type="text" id="reExtraReq" class="re-input re-mono" maxlength="60" value="' || ha(l_rec.extra_request) || '" placeholder="Leave blank for normal load"></div>');
    p('        </div>');

    p('        <div id="reUrlBox" class="re-field' || CASE WHEN l_rec.target_type <> 'EXTERNAL_URL' THEN ' is-hidden' END || '">');
    p('          <label class="re-lbl" for="reReportUrl">External / Jasper Report URL Template <span class="re-req">*</span></label>');
    p('          <input type="text" id="reReportUrl" class="re-input re-mono" maxlength="1000" value="' || ha(l_rec.report_url) || '" placeholder="https://server/report?dt={SINGLE_DATE}&amp;com={COM_ID}">');
    p('          <div class="re-ph-bar"><span>Insert placeholder:</span>');
    FOR ph IN (
        SELECT column_value AS tag FROM TABLE(SYS.ODCIVARCHAR2LIST('{SINGLE_DATE}','{FROM_DATE}','{TO_DATE}','{YEAR_MONTH}','{YEAR}','{LOCATION}','{DEPARTMENT}','{EMPLOYEE}','{COM_ID}'))
    ) LOOP
        p('            <button type="button" class="re-ph-chip" data-tag="' || ph.tag || '">' || ph.tag || '</button>');
    END LOOP;
    p('          </div>');
    p('        </div>');

    p('      </div>');
    p('    </section>');

    -- CARD 2: Visual Shared Parameter & Target Item Mapping Builder
    p('    <section class="re-card">');
    p('      <div class="re-card-head">');
    p('        <h2><span class="fa fa-filter"></span> 2. Shared Parameters &amp; Target Page Item Mapping</h2>');
    p('        <button type="button" class="re-autofill-btn" id="reAutoFillBtn" title="Fill empty item names using P&lt;PageNo&gt;_* convention"><span class="fa fa-magic"></span> Auto-Fill Item Names</button>');
    p('      </div>');
    p('      <div class="re-card-body re-param-list">');

    render_param_row('sd',   'Single Date',              'Best for daily reports (e.g. Daily Attendance Status Page 445)', l_rec.use_single_date, 'reItemSd',   l_rec.item_single_date, 'P445_ATT_DATE');
    render_param_row('ym',   'Year Month (YYYYMM)',      'Best for monthly summaries (e.g. Monthly Attendance Page 435)', l_rec.use_year_month,  'reItemYm',   l_rec.item_year_month,  'P435_YEAR_MONTH');
    render_param_row('y',    'Year (YYYY)',              'Single-year historical logs (e.g. Sick Leave Status Page 451)', l_rec.use_year,        'reItemY',    l_rec.item_year,        'P451_YEAR');
    render_param_row('dr',   'Date Range (From / To)',   'Period reports with From Date & To Date presets',               l_rec.use_date_range,  'reItemFd',   l_rec.item_from_date,   'P438_FROM_DATE', 'reItemTd', l_rec.item_to_date, 'P438_TO_DATE');
    render_param_row('yr',   'Year Range (From / To)',   'Multi-year summary reports (e.g. Leave Yearly Summary P434)',   l_rec.use_year_range,  'reItemFy',   l_rec.item_from_year,   'P434_FROM_YEAR', 'reItemTy', l_rec.item_to_year, 'P434_TO_YEAR');
    render_param_row('loc',  'Location / Branch',        'Company-scoped BRANCH_DEPO selector (cascades to Dept & Emp)',  l_rec.use_location,    'reItemLoc',  l_rec.item_location,    'P438_LOCATION');
    render_param_row('dept', 'Department',               'Company/location-scoped DEPARTMENTS selector',                  l_rec.use_department,  'reItemDept', l_rec.item_department,  'P438_DEPARTMENT');
    render_param_row('emp',  'Employee',                 'Searchable active employee picker (scoped to company)',         l_rec.use_employee,    'reItemEmp',  l_rec.item_employee,    'P449_EMPLOYEE');
    render_param_row('cat',  'Category (SL / ST)',       'Short Leave / Short Tour category selector',                    l_rec.use_category,    'reItemCat',  l_rec.item_category,    'P438_REQ_CATEGORY');

    p('      </div>');
    p('    </section>');

    -- CARD 3: Quick User Group Permissions
    p('    <section class="re-card">');
    p('      <div class="re-card-head">');
    p('        <h2><span class="fa fa-users"></span> 3. Quick User Group Access</h2>');
    p('        <span class="re-hint-pill">Super Admin always has full access</span>');
    p('      </div>');
    p('      <div class="re-card-body">');
    p('        <p class="re-sub-note">Select which User Groups can immediately see this report on Page 1000. For employee-specific Allow/Deny overrides or expiry dates, use <a href="' || ha(l_url_perm) || '">Page 1002 (Permissions)</a>.</p>');
    p('        <div class="re-grp-grid" id="reGrpGrid">');
    FOR g IN (
        SELECT ug.id,
               ug.group_name,
               CASE
                   WHEN l_edit_yn = 'Y' AND EXISTS (
                       SELECT 1
                         FROM report_group_perm gp
                        WHERE gp.report_id   = l_rep_id
                          AND gp.user_grp_id = ug.id
                          AND gp.can_view    = 'Y'
                          AND NVL(gp.com_id, -1) = NVL(l_edit_com_id, -1)
                   ) THEN 'Y'
                   WHEN l_edit_yn = 'N' AND ug.id IN (2, 9, 10) THEN 'Y'
                   ELSE 'N'
               END AS is_checked
          FROM user_group ug
         WHERE ug.id <> 1
         ORDER BY ug.id
    ) LOOP
        p('          <label class="re-grp-chip' || CASE WHEN g.is_checked = 'Y' THEN ' is-on' END || '">');
        p('            <input type="checkbox" class="re-grp-cb" value="' || g.id || '"' || CASE WHEN g.is_checked = 'Y' THEN ' checked' END || '>');
        p('            <span class="fa fa-check"></span> ' || h(g.group_name));
        p('          </label>');
    END LOOP;
    p('        </div>');
    p('      </div>');
    p('    </section>');

    p('  </div>'); -- end left col

    -- RIGHT STICKY COLUMN: LIVE CARD PREVIEW + APPEARANCE + SAVE ACTIONS
    p('  <aside class="re-col-side">');
    p('    <div class="re-sticky">');

    -- Live Preview Box
    p('      <div class="re-card">');
    p('        <div class="re-card-head"><h2><span class="fa fa-eye"></span> Live Dashboard Card Preview</h2></div>');
    p('        <div class="re-card-body">');
    p('          <div class="re-prev-card">');
    p('            <div class="re-prev-top">');
    p('              <div id="rePrevIconBox" class="re-prev-icon re-c-' || ha(l_rec.badge_color) || '"><span id="rePrevIcon" class="fa ' || ha(l_rec.icon_class) || '"></span></div>');
    p('              <span id="rePrevCat" class="re-prev-badge">' || h(l_rec.rep_typ) || '</span>');
    p('            </div>');
    p('            <div id="rePrevTitle" class="re-prev-title">' || h(NVL(l_rec.report_name, 'New Report Title')) || '</div>');
    p('            <div id="rePrevDesc" class="re-prev-desc">' || h(NVL(l_rec.description, 'Report description preview appears here.')) || '</div>');
    p('            <div id="rePrevParams" class="re-prev-params"></div>');
    p('            <div class="re-prev-foot"><span id="rePrevTarget">' || CASE WHEN l_rec.target_type = 'APEX_PAGE' THEN 'Page ' || NVL(TO_CHAR(l_rec.page_no), '?') ELSE 'External' END || '</span><span>Configure &amp; Run &rarr;</span></div>');
    p('          </div>');

    -- Color Swatches
    p('          <div class="re-field" style="margin-top:12px;">');
    p('            <label class="re-lbl">Card Accent Color</label>');
    p('            <div class="re-swatches" id="reSwatches">');
    FOR clr IN (
        SELECT column_value AS c FROM TABLE(SYS.ODCIVARCHAR2LIST('blue','emerald','cyan','amber','violet','rose','slate'))
    ) LOOP
        p('              <button type="button" class="re-swatch re-sw-' || clr.c || CASE WHEN l_rec.badge_color = clr.c THEN ' is-active' END || '" data-color="' || clr.c || '" title="' || INITCAP(clr.c) || '"></button>');
    END LOOP;
    p('            </div>');
    p('          </div>');

    -- Icon Picker
    p('          <div class="re-field" style="margin-top:10px;">');
    p('            <label class="re-lbl">Card Icon (Font APEX)</label>');
    p('            <div class="re-icons" id="reIcons">');
    FOR ic IN (
        SELECT column_value AS cls FROM TABLE(SYS.ODCIVARCHAR2LIST(
            'fa-calendar-o','fa-calendar-check-o','fa-calendar-minus-o','fa-clock-o',
            'fa-users','fa-id-card-o','fa-hand-pointer-o','fa-bar-chart',
            'fa-line-chart','fa-pie-chart','fa-money','fa-calculator',
            'fa-file-text-o','fa-briefcase','fa-building-o','fa-refresh',
            'fa-shield','fa-check-square-o'
        ))
    ) LOOP
        p('              <button type="button" class="re-ic-btn' || CASE WHEN l_rec.icon_class = ic.cls THEN ' is-active' END || '" data-icon="' || ic.cls || '" title="' || ic.cls || '"><span class="fa ' || ic.cls || '"></span></button>');
    END LOOP;
    p('            </div>');
    p('            <input type="text" id="reIconCustom" class="re-input re-mono" style="margin-top:6px;" value="' || ha(l_rec.icon_class) || '" placeholder="Or type any fa-* icon class">');
    p('          </div>');

    p('          <div class="re-err-box" id="reErrBox"></div>');
    p('          <div class="re-ok-box"  id="reOkBox"></div>');

    -- Save Action Buttons
    p('          <div class="re-save-stack">');
    p('            <button type="button" class="re-btn re-btn-primary" id="reBtnSave"><span class="fa fa-check"></span> ' || CASE WHEN l_is_edit THEN 'Save Changes' ELSE 'Create Report' END || '</button>');
    p('            <div class="re-grid-2">');
    p('              <button type="button" class="re-btn re-btn-sec" id="reBtnSaveBack"><span class="fa fa-list"></span> Save &amp; List</button>');
    p('              <button type="button" class="re-btn re-btn-sec" id="reBtnSaveNew"><span class="fa fa-plus"></span> Save &amp; New</button>');
    p('            </div>');
    IF l_is_edit THEN
        p('            <button type="button" class="re-btn re-btn-danger" id="reBtnDelete"><span class="fa fa-trash-o"></span> Delete Report</button>');
    END IF;
    p('          </div>');

    p('        </div>');
    p('      </div>');
    p('    </div>');
    p('  </aside>');

    p('</div>'); -- end workspace
    p('</div>'); -- end shell
END;
/
