-- ============================================================================
-- Oracle APEX Page 1000 - Modern Report Dashboard
-- Region Type : PL/SQL Dynamic Content (HTML markup only; < 20 KB)
-- Title       : Report Center
-- Template    : Blank with Attributes (recommended for edge-to-edge layout)
-- ============================================================================
-- Companion Page-Level Files (paste into Page 1000 attributes):
--   1. CSS -> Inline                                      : page_1000_inline.css
--   2. JavaScript -> Function and Global Variable Decl.   : page_1000_functions.js
--   3. JavaScript -> Execute when Page Loads              : page_1000_on_load.js
--   4. Processing -> Ajax Callback (3 processes)          : page_1000_ajax_callbacks.sql
--
-- Session / Bind Variables Used:
--   :USER_ID    (required) - Logged-in employee ID (EMPLOYEES.ID)
--   :G_COM_ID   (optional) - Active authorized company ID (COMPANY.ID)
-- ============================================================================
DECLARE
    l_user_id       NUMBER := CASE WHEN TRIM(:USER_ID)  IS NOT NULL THEN TO_NUMBER(TRIM(:USER_ID))  END;
    l_com_id        NUMBER := CASE WHEN TRIM(:G_COM_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:G_COM_ID)) END;
    l_emp_name      VARCHAR2(200) := 'User';
    l_emp_code      VARCHAR2(40);
    l_grp_name      VARCHAR2(100) := 'Default';
    l_com_name      VARCHAR2(200) := 'All Companies';
    l_is_admin      VARCHAR2(1)   := 'N';
    l_dash_allowed  VARCHAR2(1)   := 'N';
    l_dash_reason   VARCHAR2(50);

    l_total_reports PLS_INTEGER := 0;
    l_fav_count     PLS_INTEGER := 0;
    l_recent_count  PLS_INTEGER := 0;
    l_curr_ym       VARCHAR2(6) := TO_CHAR(SYSDATE, 'YYYYMM');
    l_curr_yr       NUMBER      := EXTRACT(YEAR FROM SYSDATE);
    l_min_yr        NUMBER      := EXTRACT(YEAR FROM SYSDATE) - 15;

    l_admin_rep_url  VARCHAR2(1000);
    l_admin_perm_url VARCHAR2(1000);

    TYPE t_cat_rec IS RECORD (
        cat_code VARCHAR2(50),
        cat_name VARCHAR2(100),
        cat_cnt  PLS_INTEGER
    );
    TYPE t_cat_tab IS TABLE OF t_cat_rec INDEX BY PLS_INTEGER;
    l_cats t_cat_tab;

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

    FUNCTION badge_pill(p_flag IN VARCHAR2, p_label IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        IF p_flag = 'R' THEN
            RETURN '<span class="rd-param-tag is-req">' || h(p_label) || ' *</span>';
        ELSIF p_flag = 'O' THEN
            RETURN '<span class="rd-param-tag">' || h(p_label) || '</span>';
        END IF;
        RETURN '';
    END badge_pill;

    FUNCTION cat_icon(p_code IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        CASE UPPER(TRIM(NVL(p_code, 'GENERAL')))
            WHEN 'ATTENDANCE' THEN RETURN 'fa-calendar-check-o';
            WHEN 'LEAVE'      THEN RETURN 'fa-calendar-minus-o';
            WHEN 'PAYROLL'    THEN RETURN 'fa-money';
            WHEN 'HR'         THEN RETURN 'fa-users';
            WHEN 'LETTER'     THEN RETURN 'fa-envelope-o';
            ELSE RETURN 'fa-folder-open-o';
        END CASE;
    END cat_icon;

    FUNCTION cat_tint(p_code IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        CASE UPPER(TRIM(NVL(p_code, 'GENERAL')))
            WHEN 'ATTENDANCE' THEN RETURN 'blue';
            WHEN 'LEAVE'      THEN RETURN 'emerald';
            WHEN 'PAYROLL'    THEN RETURN 'amber';
            WHEN 'HR'         THEN RETURN 'violet';
            WHEN 'LETTER'     THEN RETURN 'rose';
            ELSE RETURN 'slate';
        END CASE;
    END cat_tint;
BEGIN
    --------------------------------------------------------------------------
    -- 1. Load Logged-in User, Group, and Company Context
    --------------------------------------------------------------------------
    BEGIN
        SELECT TRIM(e.f_name || ' ' || e.l_name),
               TRIM(e.emp_id),
               NVL(ug.group_name, 'Default'),
               NVL(l_com_id, e.com_id)
          INTO l_emp_name, l_emp_code, l_grp_name, l_com_id
          FROM employees e
          LEFT JOIN user_group ug ON ug.id = e.user_grp
         WHERE e.id = l_user_id;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            NULL;
    END;

    -- Earliest log year (at least 10 years back, extending to earliest leave data)
    BEGIN
        SELECT GREATEST(2000, LEAST(l_curr_yr - 10,
                 NVL((SELECT MIN(allocation_year) FROM leave_allocation WHERE allocation_year BETWEEN 2000 AND l_curr_yr), l_curr_yr),
                 NVL((SELECT MIN(consum_year) FROM leave_consumption WHERE consum_year BETWEEN 2000 AND l_curr_yr), l_curr_yr)))
          INTO l_min_yr FROM DUAL;
    EXCEPTION WHEN OTHERS THEN l_min_yr := l_curr_yr - 15;
    END;

    IF l_com_id IS NOT NULL THEN
        BEGIN
            SELECT TRIM(name) INTO l_com_name FROM company WHERE id = l_com_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN NULL;
        END;
    END IF;

    l_is_admin     := pkg_report_dashboard.is_report_admin(l_user_id);
    l_dash_allowed := pkg_report_dashboard.can_show_dashboard(l_user_id, l_com_id);
    l_dash_reason  := pkg_report_dashboard.get_dashboard_reason(l_user_id, l_com_id);

    --------------------------------------------------------------------------
    -- 2. Dashboard Permission Guard
    --------------------------------------------------------------------------
    p('<div class="rd-shell" id="rdShell">');

    IF l_dash_allowed <> 'Y' THEN
        p('<div class="rd-empty-box">');
        p('  <span class="fa fa-lock" aria-hidden="true"></span>');
        p('  <h3>Report Dashboard Access Restricted</h3>');
        p('  <p>You do not currently have permission to view the Report Dashboard.</p>');
        p('  <p style="font-size:12px;">User: <strong>' || h(l_emp_name) || '</strong> (' || h(l_grp_name) || ') &bull; Status: <code>' || h(l_dash_reason) || '</code></p>');
        p('  <p style="font-size:12px;">Please contact your HR / IT Administrator to request User Group or Employee-wise report permissions.</p>');
        p('</div></div>');
        RETURN;
    END IF;

    --------------------------------------------------------------------------
    -- 3. Count Categories, Favorites, and Recent Runs for Logged-in User
    --------------------------------------------------------------------------
    FOR c IN (
        SELECT rc.rep_typ,
               MAX(rc.module_name) AS module_name,
               COUNT(*) AS cnt,
               SUM(CASE WHEN fav.report_id IS NOT NULL THEN 1 ELSE 0 END) AS fav_cnt
          FROM v_report_catalog rc
          LEFT JOIN report_user_favorite fav
                 ON fav.report_id = rc.report_id
                AND fav.emp_id    = l_user_id
         WHERE rc.is_active         = 'Y'
           AND rc.show_in_dashboard = 'Y'
           AND (rc.com_id IS NULL OR l_com_id IS NULL OR rc.com_id = l_com_id)
           AND pkg_report_dashboard.can_access_report(l_user_id, rc.report_id, l_com_id) = 'Y'
         GROUP BY rc.rep_typ
         ORDER BY CASE UPPER(TRIM(rc.rep_typ))
                      WHEN 'ATTENDANCE' THEN 10
                      WHEN 'LEAVE'      THEN 20
                      WHEN 'PAYROLL'    THEN 30
                      WHEN 'HR'         THEN 40
                      WHEN 'LETTER'     THEN 50
                      WHEN 'GENERAL'    THEN 90
                      ELSE 70
                  END,
                  MAX(rc.module_name)
    ) LOOP
        l_cats(l_cats.COUNT + 1).cat_code := c.rep_typ;
        l_cats(l_cats.COUNT).cat_name     := c.module_name;
        l_cats(l_cats.COUNT).cat_cnt      := c.cnt;
        l_total_reports := l_total_reports + c.cnt;
        l_fav_count     := l_fav_count + c.fav_cnt;
    END LOOP;

    SELECT COUNT(DISTINCT l.report_id)
      INTO l_recent_count
      FROM report_run_log l
     WHERE l.emp_id = l_user_id
       AND l.run_at >= SYSDATE - 30
       AND pkg_report_dashboard.can_access_report(l_user_id, l.report_id, l_com_id) = 'Y';

    IF l_is_admin = 'Y' THEN
        l_admin_rep_url  := APEX_PAGE.GET_URL(p_page => 1001);
        l_admin_perm_url := APEX_PAGE.GET_URL(p_page => 1002);
    END IF;

    --------------------------------------------------------------------------
    -- 4. Hero Banner
    --------------------------------------------------------------------------
    p('<div class="rd-hero">');
    p('  <div>');
    p('    <h1 class="rd-hero-title"><span class="fa fa-bar-chart" aria-hidden="true"></span> Report Dashboard</h1>');
    p('    <div class="rd-hero-meta">');
    p('      <span class="rd-hero-chip"><span class="fa fa-building-o"></span> ' || h(l_com_name) || '</span>');
    p('      <span class="rd-hero-chip"><span class="fa fa-user-o"></span> ' || h(l_emp_name) || CASE WHEN l_emp_code IS NOT NULL THEN ' (' || h(l_emp_code) || ')' END || '</span>');
    p('      <span class="rd-hero-chip"><span class="fa fa-shield"></span> ' || h(l_grp_name) || '</span>');
    p('    </div>');
    p('  </div>');
    p('  <div class="rd-hero-right">');
    p('    <div class="rd-kpi-pill"><div class="rd-kpi-num">' || l_total_reports || '</div><div class="rd-kpi-lbl">Permitted Reports</div></div>');
    p('    <div class="rd-kpi-pill"><div class="rd-kpi-num" id="rdKpiFav">' || l_fav_count || '</div><div class="rd-kpi-lbl">Favorites</div></div>');
    p('    <div class="rd-kpi-pill"><div class="rd-kpi-num">' || l_recent_count || '</div><div class="rd-kpi-lbl">Used (30d)</div></div>');
    IF l_is_admin = 'Y' THEN
        p('    <a class="rd-admin-btn" href="' || ha(l_admin_rep_url) || '"><span class="fa fa-sliders"></span> Report Setup</a>');
        p('    <a class="rd-admin-btn" href="' || ha(l_admin_perm_url) || '"><span class="fa fa-key"></span> Permissions</a>');
    END IF;
    p('  </div>');
    p('</div>');

    --------------------------------------------------------------------------
    -- 5. Search & Category Filter Toolbar
    --------------------------------------------------------------------------
    p('<div class="rd-toolbar">');
    p('  <div class="rd-search-wrap">');
    p('    <span class="fa fa-search" aria-hidden="true"></span>');
    p('    <input type="text" id="rdSearch" class="rd-search-input" placeholder="Search reports by name, page no, category, or description... (Press /)" autocomplete="off">');
    p('  </div>');
    p('  <div class="rd-pills" id="rdCatPills">');
    p('    <button type="button" class="rd-pill is-active" data-cat="ALL">All Reports <span class="rd-pill-cnt">' || l_total_reports || '</span></button>');
    p('    <button type="button" class="rd-pill" data-cat="FAV"><span class="fa fa-star"></span> Favorites <span class="rd-pill-cnt" id="rdPillFavCnt">' || l_fav_count || '</span></button>');
    FOR i IN 1 .. l_cats.COUNT LOOP
        p('    <button type="button" class="rd-pill" data-cat="' || ha(l_cats(i).cat_code) || '">' || h(l_cats(i).cat_name) || ' <span class="rd-pill-cnt">' || l_cats(i).cat_cnt || '</span></button>');
    END LOOP;
    p('  </div>');
    p('</div>');

    IF l_total_reports = 0 THEN
        p('<div class="rd-empty-box">');
        p('  <span class="fa fa-folder-open-o" aria-hidden="true"></span>');
        p('  <h3>No Reports Assigned Yet</h3>');
        p('  <p>You have access to the dashboard, but no active reports are currently assigned to your group or account.</p>');
        p('</div></div>');
        RETURN;
    END IF;

    --------------------------------------------------------------------------
    -- 6. Main Split Workspace: Left Catalog + Right Shared Parameter Panel
    --------------------------------------------------------------------------
    p('<div class="rd-workspace">');

    -- LEFT COLUMN
    p('  <div>');

    -- Recently Run quick chips (up to 5)
    DECLARE
        l_has_recent BOOLEAN := FALSE;
    BEGIN
        FOR rec IN (
            SELECT report_id, report_name
              FROM (
                  SELECT rc.report_id,
                         rc.report_name,
                         MAX(rl.run_at) AS last_run
                    FROM report_run_log rl
                    JOIN v_report_catalog rc ON rc.report_id = rl.report_id
                   WHERE rl.emp_id = l_user_id
                     AND rc.is_active = 'Y'
                     AND rc.show_in_dashboard = 'Y'
                     AND pkg_report_dashboard.can_access_report(l_user_id, rc.report_id, l_com_id) = 'Y'
                   GROUP BY rc.report_id, rc.report_name
                   ORDER BY MAX(rl.run_at) DESC
              )
             WHERE ROWNUM <= 5
        ) LOOP
            IF NOT l_has_recent THEN
                p('    <div class="rd-recent-bar"><span class="rd-recent-lbl"><span class="fa fa-history"></span> Recent:</span>');
                l_has_recent := TRUE;
            END IF;
            p('      <button type="button" class="rd-recent-chip" data-recent-id="' || rec.report_id || '">' || h(rec.report_name) || '</button>');
        END LOOP;
        IF l_has_recent THEN
            p('    </div>');
        END IF;
    END;

    -- Report Cards Grouped by Category
    p('    <div class="rd-cat-sections" id="rdGrid">');
    DECLARE
        l_curr_cat VARCHAR2(60) := NULL;
        l_sec_open BOOLEAN      := FALSE;
    BEGIN
        FOR r IN (
            SELECT rc.*,
                   CASE WHEN fav.report_id IS NOT NULL THEN 'Y' ELSE 'N' END AS is_fav,
                   COUNT(*) OVER (PARTITION BY rc.rep_typ) AS cat_total_cnt
              FROM v_report_catalog rc
              LEFT JOIN report_user_favorite fav
                     ON fav.report_id = rc.report_id
                    AND fav.emp_id    = l_user_id
             WHERE rc.is_active         = 'Y'
               AND rc.show_in_dashboard = 'Y'
               AND (rc.com_id IS NULL OR l_com_id IS NULL OR rc.com_id = l_com_id)
               AND pkg_report_dashboard.can_access_report(l_user_id, rc.report_id, l_com_id) = 'Y'
             ORDER BY CASE UPPER(TRIM(rc.rep_typ))
                          WHEN 'ATTENDANCE' THEN 10
                          WHEN 'LEAVE'      THEN 20
                          WHEN 'PAYROLL'    THEN 30
                          WHEN 'HR'         THEN 40
                          WHEN 'LETTER'     THEN 50
                          WHEN 'GENERAL'    THEN 90
                          ELSE 70
                      END,
                      rc.module_name,
                      CASE WHEN fav.report_id IS NOT NULL THEN 0 ELSE 1 END,
                      rc.sl,
                      rc.report_name
        ) LOOP
            IF l_curr_cat IS NULL OR l_curr_cat <> r.rep_typ THEN
                IF l_sec_open THEN
                    p('        </div>');
                    p('      </section>');
                END IF;
                l_curr_cat := r.rep_typ;
                l_sec_open := TRUE;
                p('      <section class="rd-cat-section" data-cat-sec="' || ha(r.rep_typ) || '">');
                p('        <div class="rd-cat-hdr">');
                p('          <div class="rd-cat-hdr-left">');
                p('            <span class="rd-cat-icon rd-c-' || cat_tint(r.rep_typ) || '"><span class="fa ' || cat_icon(r.rep_typ) || '" aria-hidden="true"></span></span>');
                p('            <h2 class="rd-cat-title">' || h(r.module_name) || '</h2>');
                p('          </div>');
                p('          <span class="rd-cat-cnt">' || r.cat_total_cnt || CASE WHEN r.cat_total_cnt = 1 THEN ' report' ELSE ' reports' END || '</span>');
                p('        </div>');
                p('        <div class="rd-grid">');
            END IF;

            DECLARE
                l_pills       VARCHAR2(2000);
                l_search_blob VARCHAR2(1200) := LOWER(r.report_name || ' ' || r.report_code || ' ' || r.rep_typ || ' ' || r.module_name || ' page ' || NVL(TO_CHAR(r.page_no), '') || ' ' || r.description);
            BEGIN
                l_pills := badge_pill(r.use_single_date, 'Date')
                        || badge_pill(r.use_year_month,  'Month')
                        || badge_pill(r.use_year,        'Year')
                        || badge_pill(r.use_date_range,  'Date Range')
                        || badge_pill(r.use_year_range,  'Year Range')
                        || badge_pill(r.use_location,    'Location')
                        || badge_pill(r.use_department,  'Department')
                        || badge_pill(r.use_employee,    'Employee')
                        || badge_pill(r.use_category,    'Category');

                p('          <div class="rd-card" tabindex="0"'
                  || ' data-id="'          || r.report_id || '"'
                  || ' data-name="'        || ha(r.report_name) || '"'
                  || ' data-desc="'        || ha(NVL(r.description, 'Configure parameters and run this report.')) || '"'
                  || ' data-cat="'         || ha(r.rep_typ) || '"'
                  || ' data-cat-label="'   || ha(r.module_name) || '"'
                  || ' data-fav="'         || r.is_fav || '"'
                  || ' data-search="'      || ha(l_search_blob) || '"'
                  || ' data-open-mode="'   || ha(r.open_mode) || '"'
                  || ' data-page-no="'     || NVL(TO_CHAR(r.page_no), '') || '"'
                  || ' data-use-sd="'      || r.use_single_date || '"'
                  || ' data-use-dr="'      || r.use_date_range || '"'
                  || ' data-use-ym="'      || r.use_year_month || '"'
                  || ' data-use-y="'       || r.use_year || '"'
                  || ' data-use-yr="'      || r.use_year_range || '"'
                  || ' data-use-loc="'     || r.use_location || '"'
                  || ' data-use-dept="'    || r.use_department || '"'
                  || ' data-use-emp="'     || r.use_employee || '"'
                  || ' data-use-cat="'     || r.use_category || '"'
                  || '>');
                p('            <div class="rd-card-top">');
                p('              <div class="rd-icon-box rd-c-' || ha(LOWER(r.badge_color)) || '"><span class="fa ' || ha(r.icon_class) || '" aria-hidden="true"></span></div>');
                p('              <div class="rd-card-actions">');
                p('                <span class="rd-cat-badge">' || h(r.module_name) || '</span>');
                p('                <button type="button" class="rd-fav-btn' || CASE WHEN r.is_fav = 'Y' THEN ' is-fav' END || '" data-fav-id="' || r.report_id || '" title="Toggle Favorite"><span class="fa ' || CASE WHEN r.is_fav = 'Y' THEN 'fa-star' ELSE 'fa-star-o' END || '"></span></button>');
                p('              </div>');
                p('            </div>');
                p('            <h3 class="rd-card-title">' || h(r.report_name) || '</h3>');
                p('            <p class="rd-card-desc">' || h(NVL(r.description, 'Run or preview this report with dynamic parameters.')) || '</p>');
                IF l_pills IS NOT NULL THEN
                    p('            <div class="rd-card-params">' || l_pills || '</div>');
                END IF;
                p('            <div class="rd-card-foot">');
                p('              <span>' || CASE WHEN r.page_no IS NOT NULL THEN 'Page ' || r.page_no ELSE 'External' END || '</span>');
                p('              <span class="rd-card-foot-cta">Configure &amp; Run &rarr;</span>');
                p('            </div>');
                p('          </div>');
            END;
        END LOOP;
        IF l_sec_open THEN
            p('        </div>');
            p('      </section>');
        END IF;
    END;
    p('    </div>');
    p('    <div class="rd-empty-box" id="rdNoMatch" style="display:none; margin-top:14px;">');
    p('      <span class="fa fa-search" aria-hidden="true"></span>');
    p('      <h3>No Matching Reports</h3>');
    p('      <p>Try a different search keyword or switch back to All Reports.</p>');
    p('    </div>');
    p('  </div>');

    -- RIGHT COLUMN: SHARED PARAMETER & LAUNCH PANEL
    p('  <aside class="rd-panel" id="rdPanel">');
    p('    <div class="rd-panel-head">');
    p('      <div class="rd-panel-eyebrow" id="rdPanelCat">SELECTED REPORT</div>');
    p('      <h2 class="rd-panel-title" id="rdPanelTitle">Select a report</h2>');
    p('      <p class="rd-panel-desc" id="rdPanelDesc">Click any report card on the left to configure filters and launch.</p>');
    p('    </div>');
    p('    <div class="rd-panel-body">');

    -- Shared Filter: Single Date (e.g. Daily Attendance Status Page 445)
    p('      <div class="rd-field is-hidden" id="rdFieldSD">');
    p('        <label class="rd-label" for="rdSingleDate"><span>Date<span class="rd-req-star" id="rdReqSD" style="display:none">*</span></span></label>');
    p('        <input type="date" id="rdSingleDate" class="rd-input" value="' || TO_CHAR(SYSDATE, 'YYYY-MM-DD') || '">');
    p('        <div class="rd-preset-row">');
    p('          <button type="button" class="rd-preset-btn" data-preset="SD_TODAY">Today</button>');
    p('          <button type="button" class="rd-preset-btn" data-preset="SD_YESTERDAY">Yesterday</button>');
    p('          <button type="button" class="rd-preset-btn" data-preset="SD_CLEAR">Clear</button>');
    p('        </div>');
    p('      </div>');

    -- Shared Filter: Year Month
    p('      <div class="rd-field is-hidden" id="rdFieldYM">');
    p('        <label class="rd-label" for="rdYearMonth"><span>Year Month<span class="rd-req-star" id="rdReqYM" style="display:none">*</span></span></label>');
    p('        <select id="rdYearMonth" class="rd-select">');
    p('          <option value="">-- All / Select Month --</option>');
    FOR m IN (
        SELECT TO_CHAR(month_dt, 'MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') AS d,
               TO_CHAR(month_dt, 'YYYYMM') AS r
          FROM (
              SELECT ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -(LEVEL - 1)) AS month_dt
                FROM DUAL
              CONNECT BY LEVEL <= 24
          )
         ORDER BY month_dt DESC
    ) LOOP
        p('          <option value="' || m.r || '"' || CASE WHEN m.r = l_curr_ym THEN ' selected' END || '>' || h(m.d) || '</option>');
    END LOOP;
    p('        </select>');
    p('      </div>');

    -- Shared Filter: Date Range
    p('      <div class="rd-field is-hidden" id="rdFieldDR">');
    p('        <div class="rd-field-row">');
    p('          <div class="rd-field">');
    p('            <label class="rd-label" for="rdFromDate"><span>From Date<span class="rd-req-star" id="rdReqFD" style="display:none">*</span></span></label>');
    p('            <input type="date" id="rdFromDate" class="rd-input">');
    p('          </div>');
    p('          <div class="rd-field">');
    p('            <label class="rd-label" for="rdToDate"><span>To Date<span class="rd-req-star" id="rdReqTD" style="display:none">*</span></span></label>');
    p('            <input type="date" id="rdToDate" class="rd-input">');
    p('          </div>');
    p('        </div>');
    p('        <div class="rd-preset-row">');
    p('          <button type="button" class="rd-preset-btn" data-preset="THIS_MONTH">This Month</button>');
    p('          <button type="button" class="rd-preset-btn" data-preset="LAST_MONTH">Last Month</button>');
    p('          <button type="button" class="rd-preset-btn" data-preset="THIS_YEAR">This Year</button>');
    p('          <button type="button" class="rd-preset-btn" data-preset="CLEAR_DATES">Clear</button>');
    p('        </div>');
    p('      </div>');

    -- Shared Filter: Single Year (every year log)
    p('<div class="rd-field is-hidden" id="rdFieldY"><label class="rd-label" for="rdYear"><span>Year<span class="rd-req-star" id="rdReqY" style="display:none">*</span></span></label><select id="rdYear" class="rd-select"><option value="">-- Select Year --</option>');
    FOR y IN REVERSE l_min_yr .. (l_curr_yr + 1) LOOP
        p('<option value="' || y || '"' || CASE WHEN y = l_curr_yr THEN ' selected' END || '>' || y || '</option>');
    END LOOP;
    p('</select></div>');

    -- Shared Filter: Year Range
    p('      <div class="rd-field is-hidden" id="rdFieldYR">');
    p('        <div class="rd-field-row">');
    p('          <div class="rd-field">');
    p('            <label class="rd-label" for="rdFromYear"><span>From Year<span class="rd-req-star" id="rdReqFY" style="display:none">*</span></span></label>');
    p('            <select id="rdFromYear" class="rd-select"><option value="">All</option>');
    FOR y IN REVERSE l_min_yr .. (l_curr_yr + 1) LOOP
        p('              <option value="' || y || '">' || y || '</option>');
    END LOOP;
    p('            </select>');
    p('          </div>');
    p('          <div class="rd-field">');
    p('            <label class="rd-label" for="rdToYear"><span>To Year<span class="rd-req-star" id="rdReqTY" style="display:none">*</span></span></label>');
    p('            <select id="rdToYear" class="rd-select"><option value="">All</option>');
    FOR y IN REVERSE l_min_yr .. (l_curr_yr + 1) LOOP
        p('              <option value="' || y || '">' || y || '</option>');
    END LOOP;
    p('            </select>');
    p('          </div>');
    p('        </div>');
    p('      </div>');

    -- Shared Filter: Location (BRANCH_DEPO scoped to :G_COM_ID)
    p('      <div class="rd-field is-hidden" id="rdFieldLoc">');
    p('        <label class="rd-label" for="rdLocation"><span>Location / Branch<span class="rd-req-star" id="rdReqLoc" style="display:none">*</span></span></label>');
    p('        <select id="rdLocation" class="rd-select">');
    p('          <option value="">All Locations</option>');
    FOR loc IN (
        SELECT b.id,
               CASE
                   WHEN TRIM(b.code) IS NOT NULL AND TRIM(b.name) IS NOT NULL
                        AND UPPER(TRIM(b.code)) <> UPPER(TRIM(b.name))
                   THEN TRIM(b.code) || ' - ' || TRIM(b.name)
                   ELSE NVL(TRIM(b.name), TRIM(b.code))
               END AS loc_name
          FROM branch_depo b
         WHERE l_com_id IS NULL
            OR EXISTS (
                SELECT 1
                  FROM employees e
                 WHERE e.branch_id = b.id
                   AND e.com_id    = l_com_id
            )
         ORDER BY UPPER(NVL(TRIM(b.name), TRIM(b.code)))
    ) LOOP
        p('          <option value="' || loc.id || '">' || h(loc.loc_name) || '</option>');
    END LOOP;
    p('        </select>');
    p('      </div>');

    -- Shared Filter: Department (cascades from Location)
    p('      <div class="rd-field is-hidden" id="rdFieldDept">');
    p('        <label class="rd-label" for="rdDepartment"><span>Department<span class="rd-req-star" id="rdReqDept" style="display:none">*</span></span></label>');
    p('        <select id="rdDepartment" class="rd-select">');
    p('          <option value="">All Departments</option>');
    FOR d IN (
        SELECT d.id, d.dept_name
          FROM departments d
         WHERE l_com_id IS NULL
            OR d.com_id = l_com_id
            OR EXISTS (
                SELECT 1 FROM employees e WHERE e.dept_id = d.id AND e.com_id = l_com_id
            )
         ORDER BY UPPER(d.dept_name)
    ) LOOP
        p('          <option value="' || d.id || '">' || h(d.dept_name) || '</option>');
    END LOOP;
    p('        </select>');
    p('      </div>');

    -- Shared Filter: Employee (searchable + cascades from Location & Department)
    p('      <div class="rd-field is-hidden" id="rdFieldEmp">');
    p('        <label class="rd-label" for="rdEmployee"><span>Employee<span class="rd-req-star" id="rdReqEmp" style="display:none">*</span></span></label>');
    p('        <input type="text" id="rdEmpFilter" class="rd-input rd-emp-filter" placeholder="Type code or name to filter employee list..." autocomplete="off">');
    p('        <select id="rdEmployee" class="rd-select">');
    p('          <option value="">All Employees</option>');
    FOR emp IN (
        SELECT e.id,
               TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name) AS emp_lbl
          FROM employees e
         WHERE (l_com_id IS NULL OR e.com_id = l_com_id)
           AND NVL(e.status, 1) = 1
         ORDER BY e.emp_id
    ) LOOP
        p('          <option value="' || emp.id || '">' || h(emp.emp_lbl) || '</option>');
    END LOOP;
    p('        </select>');
    p('      </div>');

    -- Shared Filter: Category (Short Leave / Short Tour)
    p('      <div class="rd-field is-hidden" id="rdFieldCat">');
    p('        <label class="rd-label" for="rdCategory"><span>Request Type / Category<span class="rd-req-star" id="rdReqCat" style="display:none">*</span></span></label>');
    p('        <select id="rdCategory" class="rd-select">');
    p('          <option value="">All (Short Leave &amp; Short Tour)</option>');
    p('          <option value="SHORT_LEAVE">Short Leave</option>');
    p('          <option value="SHORT_TOUR">Short Tour</option>');
    p('        </select>');
    p('      </div>');

    p('      <div class="rd-no-params-box" id="rdNoParams" style="display:none;">');
    p('        <span class="fa fa-info-circle"></span> This report uses its own built-in interactive filters. Click below to open it directly.');
    p('      </div>');

    p('      <div class="rd-error-box" id="rdErrorBox"></div>');
    p('    </div>');

    p('    <div class="rd-panel-foot">');
    p('      <div class="rd-btn-row">');
    p('        <button type="button" class="rd-btn rd-btn-primary" id="rdBtnPreview"><span class="fa fa-eye"></span> Preview</button>');
    p('        <button type="button" class="rd-btn rd-btn-secondary" id="rdBtnNewTab"><span class="fa fa-external-link"></span> New Tab</button>');
    p('      </div>');
    p('      <button type="button" class="rd-btn rd-btn-ghost" id="rdBtnReset"><span class="fa fa-undo"></span> Reset Filters</button>');
    p('    </div>');
    p('  </aside>');
    p('</div>');

    --------------------------------------------------------------------------
    -- 7. Inline Report Preview Modal Overlay
    --------------------------------------------------------------------------
    p(q'[
<div class="rd-modal-backdrop" id="rdModal" role="dialog" aria-modal="true" aria-label="Report Preview">
  <div class="rd-modal">
    <div class="rd-modal-bar">
      <div class="rd-modal-title-wrap">
        <div class="rd-modal-title" id="rdModalTitle">Report Preview</div>
        <div class="rd-modal-sub" id="rdModalSub">Loading...</div>
      </div>
      <div class="rd-modal-tools">
        <button type="button" class="rd-modal-btn" id="rdModalPrint"><span class="fa fa-print"></span> Print</button>
        <button type="button" class="rd-modal-btn" id="rdModalPopout"><span class="fa fa-external-link"></span> Full Page</button>
        <button type="button" class="rd-modal-btn is-close" id="rdModalClose"><span class="fa fa-times"></span> Close</button>
      </div>
    </div>
    <div class="rd-modal-body">
      <div class="rd-modal-loader" id="rdModalLoader">
        <span class="fa fa-spinner fa-spin fa-2x"></span>
        <span>Generating report preview...</span>
      </div>
      <iframe id="rdModalFrame" class="rd-modal-iframe" title="Report Preview Frame"></iframe>
    </div>
  </div>
</div>
</div>
]');
END;
