-- ============================================================================
-- Oracle APEX Page 1002 - Modern Report & Dashboard Permission Manager
-- Region Type : PL/SQL Dynamic Content (HTML markup only; < 24 KB)
-- Title       : Report & Dashboard Permissions
-- Template    : Blank with Attributes
-- Authorization Scheme: IS_REPORT_ADMIN
-- ============================================================================
-- Companion Page-Level Files (paste into Page 1002 attributes):
--   1. CSS -> Inline                                    : page_1002_inline.css
--   2. JavaScript -> Function and Global Variable Decl. : page_1002_functions.js
--   3. JavaScript -> Execute when Page Loads            : page_1002_on_load.js
--   4. Processing -> Ajax Callback (8 processes)        : page_1002_ajax_callbacks.sql
-- ============================================================================
DECLARE
    l_user_id      NUMBER := CASE WHEN TRIM(:USER_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:USER_ID)) END;
    l_is_admin     VARCHAR2(1);
    l_grp_cnt      PLS_INTEGER := 0;
    l_grp_grants   PLS_INTEGER := 0;
    l_emp_ovrs     PLS_INTEGER := 0;
    l_dash_rules   PLS_INTEGER := 0;
    l_url_dash     VARCHAR2(1000);
    l_url_master   VARCHAR2(1000);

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
BEGIN
    l_is_admin := pkg_report_dashboard.is_report_admin(l_user_id);

    p('<div class="pm-shell" id="pmShell">');

    IF l_is_admin <> 'Y' THEN
        p('<div class="pm-empty"><span class="fa fa-lock"></span><h3>Administrator Access Required</h3><p>Only Report Administrators (Super Admin, IT Officer, Admin) can manage report and dashboard permissions.</p></div></div>');
        RETURN;
    END IF;

    -- Summary KPIs
    SELECT COUNT(*) INTO l_grp_cnt    FROM user_group;
    SELECT COUNT(*) INTO l_grp_grants FROM report_group_perm WHERE can_view = 'Y';
    SELECT COUNT(*) INTO l_emp_ovrs   FROM report_emp_perm;
    SELECT COUNT(*) INTO l_dash_rules FROM report_dashboard_access;

    l_url_dash   := APEX_PAGE.GET_URL(p_page => 1000);
    l_url_master := APEX_PAGE.GET_URL(p_page => 1001);

    --------------------------------------------------------------------------
    -- 1. Hero Header
    --------------------------------------------------------------------------
    p('<div class="pm-hero">');
    p('  <div>');
    p('    <h1 class="pm-hero-title"><span class="fa fa-key"></span> Report &amp; Dashboard Permission Manager</h1>');
    p('    <p class="pm-hero-sub">Control User Group grants, Employee Allow/Deny overrides, Dashboard visibility, and audit effective access in real time.</p>');
    p('  </div>');
    p('  <div class="pm-hero-right">');
    p('    <div class="pm-kpi"><div class="pm-kpi-num">' || l_grp_cnt || '</div><div class="pm-kpi-lbl">User Groups</div></div>');
    p('    <div class="pm-kpi"><div class="pm-kpi-num" id="pmKpiGrp">' || l_grp_grants || '</div><div class="pm-kpi-lbl">Group Grants</div></div>');
    p('    <div class="pm-kpi"><div class="pm-kpi-num" id="pmKpiEmp">' || l_emp_ovrs || '</div><div class="pm-kpi-lbl">Emp Overrides</div></div>');
    p('    <div class="pm-kpi"><div class="pm-kpi-num" id="pmKpiDash">' || l_dash_rules || '</div><div class="pm-kpi-lbl">Dashboard Rules</div></div>');
    p('    <a class="pm-hbtn" href="' || ha(l_url_dash)   || '"><span class="fa fa-arrow-left"></span> Dashboard</a>');
    p('    <a class="pm-hbtn" href="' || ha(l_url_master) || '"><span class="fa fa-sliders"></span> Report Setup</a>');
    p('  </div>');
    p('</div>');

    --------------------------------------------------------------------------
    -- 2. Modern 4-Tab Navigation Bar
    --------------------------------------------------------------------------
    p('<div class="pm-tabs" id="pmTabs">');
    p('  <button type="button" class="pm-tab is-active" data-tab="GROUPS"><span class="fa fa-users"></span> 1. User Group Permissions</button>');
    p('  <button type="button" class="pm-tab" data-tab="EMPLOYEES"><span class="fa fa-user-plus"></span> 2. Employee Overrides <span class="pm-tab-cnt" id="pmTabEmpCnt">' || l_emp_ovrs || '</span></button>');
    p('  <button type="button" class="pm-tab" data-tab="DASHBOARD"><span class="fa fa-eye"></span> 3. Dashboard Visibility <span class="pm-tab-cnt" id="pmTabDashCnt">' || l_dash_rules || '</span></button>');
    p('  <button type="button" class="pm-tab" data-tab="SIMULATOR"><span class="fa fa-shield"></span> 4. Effective Permission Simulator</button>');
    p('</div>');

    --------------------------------------------------------------------------
    -- TAB 1: USER GROUP PERMISSIONS
    --------------------------------------------------------------------------
    p('<section class="pm-pane is-active" data-pane="GROUPS">');
    p('  <div class="pm-grp-layout">');

    -- Left Sidebar: User Group List
    p('    <aside class="pm-card pm-grp-list-card">');
    p('      <div class="pm-card-head"><h2><span class="fa fa-users"></span> Select User Group</h2></div>');
    p('      <div class="pm-grp-items" id="pmGrpList">');
    FOR g IN (
        SELECT ug.id,
               ug.group_name,
               (SELECT COUNT(*) FROM employees e WHERE e.user_grp = ug.id AND NVL(e.status, 1) = 1) AS usr_cnt,
               (SELECT COUNT(*) FROM report_group_perm gp WHERE gp.user_grp_id = ug.id AND gp.can_view = 'Y' AND gp.com_id IS NULL) AS rep_cnt
          FROM user_group ug
         ORDER BY CASE WHEN ug.id = 1 THEN 0 ELSE 1 END, ug.id
    ) LOOP
        p('        <button type="button" class="pm-grp-item" data-gid="' || g.id || '" data-gname="' || ha(g.group_name) || '" data-super="' || CASE WHEN g.id = 1 THEN 'Y' ELSE 'N' END || '">');
        p('          <div class="pm-grp-top"><span class="pm-grp-name">' || h(g.group_name) || '</span>'
          || CASE WHEN g.id = 1
                  THEN '<span class="pm-badge is-super">Full Access</span>'
                  ELSE '<span class="pm-badge" data-gcnt="' || g.id || '">' || g.rep_cnt || '</span>'
             END || '</div>');
        p('          <div class="pm-grp-sub">' || g.usr_cnt || ' active employee(s)</div>');
        p('        </button>');
    END LOOP;
    p('      </div>');
    p('    </aside>');

    -- Right Panel: Report Permission Matrix for Selected Group
    p('    <div class="pm-card">');
    p('      <div class="pm-card-head pm-mat-head">');
    p('        <div>');
    p('          <h2 id="pmMatTitle">Group Permissions</h2>');
    p('          <div class="pm-sub" id="pmMatSub">Select a user group on the left to assign reports.</div>');
    p('        </div>');
    p('        <div class="pm-mat-controls">');
    p('          <select id="pmGrpCom" class="pm-select pm-sm" title="Company Scope">');
    p('            <option value="">All Companies (Global)</option>');
    FOR c IN (SELECT id, name FROM company ORDER BY name) LOOP
        p('            <option value="' || c.id || '">' || h(c.name) || '</option>');
    END LOOP;
    p('          </select>');
    p('          <button type="button" class="pm-btn pm-btn-sec pm-sm" id="pmBtnSelAll">Select All</button>');
    p('          <button type="button" class="pm-btn pm-btn-sec pm-sm" id="pmBtnClrAll">Clear</button>');
    p('          <button type="button" class="pm-btn pm-btn-primary" id="pmBtnSaveGrp"><span class="fa fa-check"></span> Save Group Permissions</button>');
    p('        </div>');
    p('      </div>');

    p('      <div class="pm-card-body">');
    p('        <div class="pm-super-banner" id="pmSuperBanner" style="display:none;"><span class="fa fa-shield"></span> <strong>Super Admin (Group 1)</strong> automatically has full access to all active reports and the dashboard. No manual assignment is required.</div>');

    p('        <div class="pm-mat-tools" id="pmMatTools">');
    p('          <div class="pm-search-wrap"><span class="fa fa-search"></span><input type="text" id="pmRepSearch" class="pm-input pm-pl" placeholder="Filter reports by name or module..." autocomplete="off"></div>');
    p('          <div class="pm-copy-box">');
    p('            <select id="pmCopyFrom" class="pm-select pm-sm"><option value="">Copy from group...</option>');
    FOR g IN (SELECT id, group_name FROM user_group WHERE id <> 1 ORDER BY id) LOOP
        p('              <option value="' || g.id || '">' || h(g.group_name) || '</option>');
    END LOOP;
    p('            </select>');
    p('            <button type="button" class="pm-btn pm-btn-sec pm-sm" id="pmBtnCopyGrp"><span class="fa fa-copy"></span> Copy</button>');
    p('          </div>');
    p('        </div>');

    p('        <div class="pm-rep-grid" id="pmRepGrid">');
    FOR r IN (
        SELECT rc.report_id, rc.report_name, rc.rep_typ, rc.page_no, rc.icon_class, rc.badge_color, rc.com_id
          FROM v_report_catalog rc
         WHERE rc.is_active = 'Y'
         ORDER BY rc.rep_typ, rc.sl, rc.report_name
    ) LOOP
        p('          <label class="pm-rep-tile" data-rid="' || r.report_id || '" data-search="' || ha(LOWER(r.report_name || ' ' || r.rep_typ || ' ' || r.page_no)) || '">');
        p('            <input type="checkbox" class="pm-rep-cb" value="' || r.report_id || '">');
        p('            <div class="pm-rep-ic pm-c-' || ha(LOWER(r.badge_color)) || '"><span class="fa ' || ha(r.icon_class) || '"></span></div>');
        p('            <div class="pm-rep-txt">');
        p('              <div class="pm-rep-name">' || h(r.report_name) || '</div>');
        p('              <div class="pm-rep-meta"><span>' || h(r.rep_typ) || '</span>' || CASE WHEN r.page_no IS NOT NULL THEN ' &bull; Page ' || r.page_no END || '</div>');
        p('            </div>');
        p('            <span class="pm-check-dot"><span class="fa fa-check"></span></span>');
        p('          </label>');
    END LOOP;
    p('        </div>');
    p('      </div>');
    p('    </div>');
    p('  </div>');
    p('</section>');

    --------------------------------------------------------------------------
    -- TAB 2: EMPLOYEE-WISE PERMISSION OVERRIDES (ALLOW / DENY)
    --------------------------------------------------------------------------
    p('<section class="pm-pane" data-pane="EMPLOYEES">');
    p('  <div class="pm-card" style="margin-bottom:16px;">');
    p('    <div class="pm-card-head"><h2><span class="fa fa-user-plus"></span> Grant Extra Report (ALLOW) or Revoke Group Access (DENY)</h2></div>');
    p('    <div class="pm-card-body">');
    p('      <div class="pm-grid-3">');
    p('        <div class="pm-field">');
    p('          <label class="pm-lbl" for="pmEmpSelect">Employee <span class="pm-req">*</span></label>');
    p('          <input type="text" id="pmEmpFilter" class="pm-input pm-filter-inp" placeholder="Type code or name..." autocomplete="off">');
    p('          <select id="pmEmpSelect" class="pm-select">');
    p('            <option value="">-- Select Employee --</option>');
    FOR e IN (
        SELECT e.id,
               TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name) || ' [' || NVL(ug.group_name, 'Default') || ']' AS lbl
          FROM employees e
          LEFT JOIN user_group ug ON ug.id = e.user_grp
         WHERE NVL(e.status, 1) = 1
         ORDER BY e.emp_id
    ) LOOP
        p('            <option value="' || e.id || '">' || h(e.lbl) || '</option>');
    END LOOP;
    p('          </select>');
    p('        </div>');

    p('        <div class="pm-field">');
    p('          <label class="pm-lbl" for="pmEmpReport">Report <span class="pm-req">*</span></label>');
    p('          <select id="pmEmpReport" class="pm-select">');
    p('            <option value="">-- Select Report --</option>');
    FOR r IN (SELECT report_id, '[' || rep_typ || '] ' || report_name AS lbl FROM v_report_catalog WHERE is_active = 'Y' ORDER BY sl, report_name) LOOP
        p('            <option value="' || r.report_id || '">' || h(r.lbl) || '</option>');
    END LOOP;
    p('          </select>');
    p('        </div>');

    p('        <div class="pm-field">');
    p('          <label class="pm-lbl" for="pmEmpCom">Company Scope</label>');
    p('          <select id="pmEmpCom" class="pm-select"><option value="">All Companies (Global)</option>');
    FOR c IN (SELECT id, name FROM company ORDER BY name) LOOP
        p('            <option value="' || c.id || '">' || h(c.name) || '</option>');
    END LOOP;
    p('          </select>');
    p('        </div>');
    p('      </div>');

    p('      <div class="pm-grid-4">');
    p('        <div class="pm-field">');
    p('          <label class="pm-lbl">Override Mode</label>');
    p('          <input type="hidden" id="pmEmpMode" value="ALLOW">');
    p('          <div class="pm-seg2" id="pmEmpModeSeg">');
    p('            <button type="button" class="pm-s2 is-allow is-active" data-val="ALLOW"><span class="fa fa-check-circle"></span> ALLOW</button>');
    p('            <button type="button" class="pm-s2 is-deny" data-val="DENY"><span class="fa fa-ban"></span> DENY</button>');
    p('          </div>');
    p('        </div>');
    p('        <div class="pm-field"><label class="pm-lbl" for="pmEmpFrom">Valid From <span class="pm-opt">(optional)</span></label><input type="date" id="pmEmpFrom" class="pm-input"></div>');
    p('        <div class="pm-field"><label class="pm-lbl" for="pmEmpTo">Valid To <span class="pm-opt">(optional)</span></label><input type="date" id="pmEmpTo" class="pm-input"></div>');
    p('        <div class="pm-field"><label class="pm-lbl" for="pmEmpRem">Remarks</label><input type="text" id="pmEmpRem" class="pm-input" maxlength="200" placeholder="Reason for grant or restriction"></div>');
    p('      </div>');

    p('      <div class="pm-form-foot">');
    p('        <label class="pm-chk-lbl"><input type="checkbox" id="pmEmpExport" checked> Allow Export / Print</label>');
    p('        <div class="pm-btn-group">');
    p('          <button type="button" class="pm-btn pm-btn-sec" id="pmBtnEmpReset">Reset</button>');
    p('          <button type="button" class="pm-btn pm-btn-primary" id="pmBtnSaveEmp"><span class="fa fa-save"></span> Save Employee Override</button>');
    p('        </div>');
    p('      </div>');
    p('    </div>');
    p('  </div>');

    -- Active Employee Overrides Table
    p('  <div class="pm-card">');
    p('    <div class="pm-card-head">');
    p('      <h2><span class="fa fa-list"></span> Employee-Wise Overrides</h2>');
    p('      <div class="pm-search-wrap" style="max-width:280px;"><span class="fa fa-search"></span><input type="text" id="pmEmpTblSearch" class="pm-input pm-pl pm-sm" placeholder="Filter overrides..."></div>');
    p('    </div>');
    p('    <div class="pm-tbl-wrap">');
    p('      <table class="pm-tbl"><thead><tr><th>Employee</th><th>Group</th><th>Report</th><th>Company</th><th>Mode</th><th>Validity</th><th>Remarks</th><th style="width:120px;">Action</th></tr></thead>');
    p('      <tbody id="pmEmpTbody">');
    FOR ep IN (
        SELECT ep.perm_id, ep.emp_id, TRIM(e.emp_id) AS emp_code, TRIM(e.f_name || ' ' || e.l_name) AS emp_name,
               NVL(ug.group_name, 'Default') AS group_name, ep.report_id, rep.report_name,
               ep.com_id, NVL(c.name, 'All Companies') AS com_name, ep.access_mode, ep.can_export,
               TO_CHAR(ep.valid_from, 'YYYY-MM-DD') AS vf_iso, TO_CHAR(ep.valid_to, 'YYYY-MM-DD') AS vt_iso,
               TO_CHAR(ep.valid_from, 'DD-MON-YYYY') AS vf_d, TO_CHAR(ep.valid_to, 'DD-MON-YYYY') AS vt_d,
               CASE WHEN ep.valid_to IS NOT NULL AND TRUNC(SYSDATE) > TRUNC(ep.valid_to) THEN 'Expired'
                    WHEN ep.valid_from IS NOT NULL AND TRUNC(SYSDATE) < TRUNC(ep.valid_from) THEN 'Scheduled'
                    ELSE 'Active' END AS v_stat, ep.remarks
          FROM report_emp_perm ep
          JOIN employees e ON e.id = ep.emp_id
          JOIN reports rep ON rep.report_id = ep.report_id
          LEFT JOIN user_group ug ON ug.id = e.user_grp
          LEFT JOIN company c ON c.id = ep.com_id
         ORDER BY NVL(ep.upd_date, ep.ent_date) DESC, ep.perm_id DESC
    ) LOOP
        p('        <tr data-search="' || ha(LOWER(ep.emp_code || ' ' || ep.emp_name || ' ' || ep.report_name || ' ' || ep.access_mode)) || '">');
        p('          <td><strong>' || h(ep.emp_code) || '</strong><div class="pm-cell-sub">' || h(ep.emp_name) || '</div></td>');
        p('          <td>' || h(ep.group_name) || '</td>');
        p('          <td>' || h(ep.report_name) || '</td>');
        p('          <td>' || h(ep.com_name) || '</td>');
        p('          <td><span class="pm-pill-tag ' || CASE WHEN ep.access_mode = 'ALLOW' THEN 'is-allow' ELSE 'is-deny' END || '">' || h(ep.access_mode) || '</span></td>');
        p('          <td><span class="pm-pill-tag is-' || LOWER(ep.v_stat) || '">' || h(ep.v_stat) || '</span>'
          || CASE WHEN ep.vf_d IS NOT NULL OR ep.vt_d IS NOT NULL THEN '<div class="pm-cell-sub">' || NVL(ep.vf_d, 'Any') || ' &rarr; ' || NVL(ep.vt_d, 'No Expiry') || '</div>' END || '</td>');
        p('          <td>' || h(ep.remarks) || '</td>');
        p('          <td><div class="pm-row-acts">'
          || '<button type="button" class="pm-ic-act is-edit" data-emp-edit="1"'
          || ' data-eid="' || ep.emp_id || '" data-rid="' || ep.report_id || '" data-cid="' || NVL(TO_CHAR(ep.com_id),'') || '"'
          || ' data-mode="' || ep.access_mode || '" data-exp="' || ep.can_export || '" data-vf="' || ha(ep.vf_iso) || '" data-vt="' || ha(ep.vt_iso) || '" data-rem="' || ha(ep.remarks) || '" title="Edit"><span class="fa fa-pencil"></span></button>'
          || '<button type="button" class="pm-ic-act is-del" data-del-emp-perm="' || ep.perm_id || '" title="Remove"><span class="fa fa-trash-o"></span></button>'
          || '</div></td>');
        p('        </tr>');
    END LOOP;
    p('      </tbody></table>');
    p('    </div>');
    p('  </div>');
    p('</section>');

    --------------------------------------------------------------------------
    -- TAB 3: DASHBOARD VISIBILITY CONTROL (SHOW / HIDE DASHBOARD)
    --------------------------------------------------------------------------
    p('<section class="pm-pane" data-pane="DASHBOARD">');
    p('  <div class="pm-info-banner"><span class="fa fa-info-circle"></span> <strong>Smart Default Active:</strong> Users automatically see the Report Dashboard (Page 1000) when they have at least 1 permitted report. Add explicit rules below to force-hide (<code>DENY</code>) or force-show (<code>ALLOW</code>) the dashboard for a specific User Group or Employee.</div>');

    p('  <div class="pm-card" style="margin-bottom:16px;">');
    p('    <div class="pm-card-head"><h2><span class="fa fa-eye"></span> Add Dashboard Visibility Rule</h2></div>');
    p('    <div class="pm-card-body">');
    p('      <div class="pm-grid-4">');
    p('        <div class="pm-field">');
    p('          <label class="pm-lbl">Apply Rule To</label>');
    p('          <input type="hidden" id="pmDashScope" value="GROUP">');
    p('          <div class="pm-seg2" id="pmDashScopeSeg">');
    p('            <button type="button" class="pm-s2 is-active" data-val="GROUP">User Group</button>');
    p('            <button type="button" class="pm-s2" data-val="EMPLOYEE">Employee</button>');
    p('          </div>');
    p('        </div>');

    p('        <div class="pm-field" id="pmDashGrpWrap">');
    p('          <label class="pm-lbl" for="pmDashGrp">User Group <span class="pm-req">*</span></label>');
    p('          <select id="pmDashGrp" class="pm-select"><option value="">-- Select Group --</option>');
    FOR g IN (SELECT id, group_name FROM user_group WHERE id <> 1 ORDER BY id) LOOP
        p('            <option value="' || g.id || '">' || h(g.group_name) || '</option>');
    END LOOP;
    p('          </select>');
    p('        </div>');

    p('        <div class="pm-field is-hidden" id="pmDashEmpWrap">');
    p('          <label class="pm-lbl" for="pmDashEmp">Employee <span class="pm-req">*</span></label>');
    p('          <input type="text" id="pmDashEmpFilter" class="pm-input pm-filter-inp" placeholder="Type code or name..." autocomplete="off">');
    p('          <select id="pmDashEmp" class="pm-select"><option value="">-- Select Employee --</option></select>');
    p('        </div>');

    p('        <div class="pm-field">');
    p('          <label class="pm-lbl" for="pmDashCom">Company Scope</label>');
    p('          <select id="pmDashCom" class="pm-select"><option value="">All Companies (Global)</option>');
    FOR c IN (SELECT id, name FROM company ORDER BY name) LOOP
        p('            <option value="' || c.id || '">' || h(c.name) || '</option>');
    END LOOP;
    p('          </select>');
    p('        </div>');

    p('        <div class="pm-field">');
    p('          <label class="pm-lbl">Dashboard Access</label>');
    p('          <input type="hidden" id="pmDashMode" value="DENY">');
    p('          <div class="pm-seg2" id="pmDashModeSeg">');
    p('            <button type="button" class="pm-s2 is-allow" data-val="ALLOW">ALLOW</button>');
    p('            <button type="button" class="pm-s2 is-deny is-active" data-val="DENY">DENY</button>');
    p('          </div>');
    p('        </div>');
    p('      </div>');

    p('      <div class="pm-form-foot">');
    p('        <input type="text" id="pmDashRem" class="pm-input" style="max-width:460px;" maxlength="200" placeholder="Optional remarks (e.g. Hide report hub for contractors)">');
    p('        <button type="button" class="pm-btn pm-btn-primary" id="pmBtnSaveDash"><span class="fa fa-save"></span> Save Dashboard Rule</button>');
    p('      </div>');
    p('    </div>');
    p('  </div>');

    p('  <div class="pm-card">');
    p('    <div class="pm-card-head"><h2><span class="fa fa-list"></span> Explicit Dashboard Rules</h2></div>');
    p('    <div class="pm-tbl-wrap">');
    p('      <table class="pm-tbl"><thead><tr><th>Scope</th><th>Target</th><th>Company</th><th>Access</th><th>Remarks</th><th style="width:90px;">Action</th></tr></thead>');
    p('      <tbody id="pmDashTbody">');
    FOR d IN (
        SELECT d.access_id, d.scope_type,
               CASE WHEN d.scope_type = 'GROUP' THEN ug.group_name
                    ELSE TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name) END AS target_name,
               NVL(c.name, 'All Companies') AS com_name, d.access_mode, d.remarks
          FROM report_dashboard_access d
          LEFT JOIN user_group ug ON ug.id = d.user_grp_id
          LEFT JOIN employees e   ON e.id  = d.emp_id
          LEFT JOIN company c     ON c.id  = d.com_id
         ORDER BY d.scope_type, NVL(d.upd_date, d.ent_date) DESC, d.access_id DESC
    ) LOOP
        p('        <tr>');
        p('          <td><span class="pm-pill-tag">' || h(d.scope_type) || '</span></td>');
        p('          <td><strong>' || h(d.target_name) || '</strong></td>');
        p('          <td>' || h(d.com_name) || '</td>');
        p('          <td><span class="pm-pill-tag ' || CASE WHEN d.access_mode = 'ALLOW' THEN 'is-allow' ELSE 'is-deny' END || '">' || h(d.access_mode) || '</span></td>');
        p('          <td>' || h(d.remarks) || '</td>');
        p('          <td><button type="button" class="pm-ic-act is-del" data-del-dash="' || d.access_id || '" title="Remove"><span class="fa fa-trash-o"></span></button></td>');
        p('        </tr>');
    END LOOP;
    p('      </tbody></table>');
    p('    </div>');
    p('  </div>');
    p('</section>');

    --------------------------------------------------------------------------
    -- TAB 4: EFFECTIVE PERMISSION SIMULATOR
    --------------------------------------------------------------------------
    p('<section class="pm-pane" data-pane="SIMULATOR">');
    p('  <div class="pm-card" style="margin-bottom:16px;">');
    p('    <div class="pm-card-head"><h2><span class="fa fa-shield"></span> Check Any Employee''s Effective Dashboard &amp; Report Access</h2></div>');
    p('    <div class="pm-card-body">');
    p('      <div class="pm-grid-3">');
    p('        <div class="pm-field">');
    p('          <label class="pm-lbl" for="pmSimEmp">Select Employee <span class="pm-req">*</span></label>');
    p('          <input type="text" id="pmSimEmpFilter" class="pm-input pm-filter-inp" placeholder="Type code or name..." autocomplete="off">');
    p('          <select id="pmSimEmp" class="pm-select"><option value="">-- Select Employee --</option></select>');
    p('        </div>');
    p('        <div class="pm-field">');
    p('          <label class="pm-lbl" for="pmSimCom">Evaluate Under Company</label>');
    p('          <select id="pmSimCom" class="pm-select"><option value="">Employee''s Own Company</option>');
    FOR c IN (SELECT id, name FROM company ORDER BY name) LOOP
        p('            <option value="' || c.id || '">' || h(c.name) || '</option>');
    END LOOP;
    p('          </select>');
    p('        </div>');
    p('        <div class="pm-field" style="justify-content:flex-end;">');
    p('          <button type="button" class="pm-btn pm-btn-primary" id="pmBtnSimulate" style="height:38px;"><span class="fa fa-play"></span> Run Permission Audit</button>');
    p('        </div>');
    p('      </div>');
    p('    </div>');
    p('  </div>');

    p('  <div id="pmSimResult" style="display:none;">');
    p('    <div class="pm-verdict" id="pmSimVerdict"></div>');
    p('    <div class="pm-card">');
    p('      <div class="pm-card-head"><h2 id="pmSimTblTitle">Effective Report Access</h2></div>');
    p('      <div class="pm-tbl-wrap">');
    p('        <table class="pm-tbl"><thead><tr><th>Module</th><th>Report Name</th><th>Page</th><th>Effective Access</th><th>Precedence Reason</th><th style="width:160px;">Quick Override</th></tr></thead>');
    p('        <tbody id="pmSimTbody"></tbody></table>');
    p('      </div>');
    p('    </div>');
    p('  </div>');
    p('</section>');

    p('<div class="pm-toast" id="pmToast"></div>');
    p('</div>');
END;
/
