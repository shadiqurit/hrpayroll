-- ============================================================================
-- Oracle APEX Page 445 - Daily Attendance Status Report
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Bind Variables:
--   :G_COM_ID         (required) - Active authorized Company ID (COMPANY.ID)
--   :P445_DATE        (required) - Attendance Date (also checks P445_ATT_DATE)
--   :P445_LOCATION    (optional) - BRANCH_DEPO.ID (EMPLOYEES.BRANCH_ID)
--   :P445_DEPARTMENT  (optional) - DEPARTMENTS.ID (EMPLOYEES.DEPT_ID)
--   :PRINT_TIME       (optional) - Formatted print timestamp; fallback SYSDATE
--   P445_SECTION      (optional) - Legacy section label via session state
-- ============================================================================
DECLARE
  l_com_id           NUMBER;
  l_loc_id           NUMBER;
  l_dept_id          NUMBER;
  l_raw_date         VARCHAR2(40);
  l_att_date         DATE;
  l_section_disp     VARCHAR2(120);
  l_print_time       VARCHAR2(100);
  l_com_found        BOOLEAN := FALSE;
  l_com_name         VARCHAR2(200);
  l_com_code         VARCHAR2(30);
  l_logo_url         VARCHAR2(500);
  c_default_logo_url CONSTANT VARCHAR2(500) :=
    'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png';
  l_filter_loc_name  VARCHAR2(120);
  l_filter_dept_name VARCHAR2(120);
  l_curr_loc         VARCHAR2(200) := NULL;
  l_curr_dept        VARCHAR2(200) := NULL;
  l_group_open       BOOLEAN       := FALSE;
  l_group_count      PLS_INTEGER   := 0;

  -- Group & Grand summary counters
  l_grp_total   PLS_INTEGER := 0; l_tot_total   PLS_INTEGER := 0;
  l_grp_present PLS_INTEGER := 0; l_tot_present PLS_INTEGER := 0;
  l_grp_absent  PLS_INTEGER := 0; l_tot_absent  PLS_INTEGER := 0;
  l_grp_leave   PLS_INTEGER := 0; l_tot_leave   PLS_INTEGER := 0;
  l_grp_tour    PLS_INTEGER := 0; l_tot_tour    PLS_INTEGER := 0;
  l_grp_holiday PLS_INTEGER := 0; l_tot_holiday PLS_INTEGER := 0;
  l_grp_late    PLS_INTEGER := 0; l_tot_late    PLS_INTEGER := 0;
  l_grp_early   PLS_INTEGER := 0; l_tot_early   PLS_INTEGER := 0;
  l_stat_cls    VARCHAR2(20);

  c_tbl_head CONSTANT VARCHAR2(1200) :=
    '<table class="att-tbl"><colgroup>' ||
    '<col class="c-code"><col class="c-emp"><col class="c-desg"><col class="c-stat">' ||
    '<col class="c-in"><col class="c-out"><col class="c-late"><col class="c-early">' ||
    '<col class="c-loc-in"><col class="c-loc-out"></colgroup><thead><tr>' ||
    '<th rowspan="2">Code</th><th rowspan="2">Employee Name</th><th rowspan="2">Designation</th>' ||
    '<th rowspan="2">Status</th><th rowspan="2">IN<br/>Time</th><th rowspan="2">OUT<br/>Time</th>' ||
    '<th rowspan="2">Late<br/>IN</th><th rowspan="2">Early<br/>Out</th><th colspan="2">Location</th>' ||
    '</tr><tr><th>IN</th><th>OUT</th></tr></thead><tbody>';

  FUNCTION esc (p_val IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN HTF.ESCAPE_SC(NVL(p_val, ''));
  END esc;

  FUNCTION fmt_int (p_val IN NUMBER) RETURN VARCHAR2 IS
  BEGIN
    RETURN TO_CHAR(NVL(p_val, 0), 'FM999999990');
  END fmt_int;

  FUNCTION parse_date (p_str IN VARCHAR2) RETURN DATE IS
    l_raw VARCHAR2(40) := UPPER(TRIM(p_str));
  BEGIN
    IF l_raw IS NULL THEN RETURN NULL; END IF;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'YYYY-MM-DD')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD/MM/YYYY')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MM-YYYY')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'MM/DD/YYYY')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw)); EXCEPTION WHEN OTHERS THEN NULL; END;
    RETURN NULL;
  END parse_date;

  PROCEDURE render_summary (
    p_title    IN VARCHAR2,
    p_total    IN PLS_INTEGER,
    p_present  IN PLS_INTEGER,
    p_late     IN PLS_INTEGER,
    p_early    IN PLS_INTEGER,
    p_absent   IN PLS_INTEGER,
    p_tour     IN PLS_INTEGER,
    p_leave    IN PLS_INTEGER,
    p_holiday  IN PLS_INTEGER,
    p_is_grand IN BOOLEAN DEFAULT FALSE
  ) IS
  BEGIN
    sys.htp.p(
      '<div class="summary-wrap' || CASE WHEN p_is_grand THEN ' grand-summary' ELSE '' END || '">' ||
      CASE WHEN p_title IS NOT NULL THEN '<div class="summary-title">' || esc(p_title) || '</div>' ELSE '' END ||
      '<div class="summary"><table>' ||
      '<tr><td>Total Present:</td><td class="tr">'   || fmt_int(p_present) || '</td></tr>' ||
      '<tr><td>Total LateIn:</td><td class="tr">'    || fmt_int(p_late)    || '</td></tr>' ||
      '<tr><td>Total EarlyOut:</td><td class="tr">'  || fmt_int(p_early)   || '</td></tr>' ||
      '<tr><td>Total Employees:</td><td class="tr">' || fmt_int(p_total)   || '</td></tr>' ||
      '</table><table>' ||
      '<tr><td>Total Absent:</td><td class="tr">'    || fmt_int(p_absent)  || '</td></tr>' ||
      '<tr><td>Total Tour:</td><td class="tr">'      || fmt_int(p_tour)    || '</td></tr>' ||
      '<tr><td>Total Leave:</td><td class="tr">'     || fmt_int(p_leave)   || '</td></tr>' ||
      '<tr><td>Total Holiday:</td><td class="tr">'   || fmt_int(p_holiday) || '</td></tr>' ||
      '</table></div></div>'
    );
  END render_summary;

  PROCEDURE close_current_group IS
  BEGIN
    IF l_group_open THEN
      sys.htp.p('</tbody></table>');
      render_summary(NULL, l_grp_total, l_grp_present, l_grp_late, l_grp_early,
                     l_grp_absent, l_grp_tour, l_grp_leave, l_grp_holiday);
      sys.htp.p('</div>');
      l_group_open := FALSE;
    END IF;
    l_grp_total := 0; l_grp_present := 0; l_grp_absent := 0; l_grp_leave := 0;
    l_grp_tour  := 0; l_grp_holiday := 0; l_grp_late   := 0; l_grp_early := 0;
  END close_current_group;
BEGIN
  l_print_time := NVL(
    TRIM(:PRINT_TIME),
    TO_CHAR(SYSDATE, 'DD-MON-RR  HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
  );

  IF TRIM(:G_COM_ID) IS NOT NULL AND REGEXP_LIKE(TRIM(:G_COM_ID), '^[0-9]+$') THEN
    l_com_id := TO_NUMBER(TRIM(:G_COM_ID));
  END IF;

  -- Primary :P445_DATE bind with safe fallback to P445_ATT_DATE session state
  l_raw_date := COALESCE(
    TRIM(:P445_DATE),
    TRIM(APEX_UTIL.GET_SESSION_STATE('P445_ATT_DATE'))
  );
  l_att_date := parse_date(l_raw_date);

  IF TRIM(:P445_LOCATION) IS NOT NULL AND REGEXP_LIKE(TRIM(:P445_LOCATION), '^[0-9]+$') THEN
    l_loc_id := TO_NUMBER(TRIM(:P445_LOCATION));
  END IF;
  IF TRIM(:P445_DEPARTMENT) IS NOT NULL AND REGEXP_LIKE(TRIM(:P445_DEPARTMENT), '^[0-9]+$') THEN
    l_dept_id := TO_NUMBER(TRIM(:P445_DEPARTMENT));
  END IF;

  l_section_disp := TRIM(APEX_UTIL.GET_SESSION_STATE('P445_SECTION'));

  IF l_com_id IS NOT NULL THEN
    BEGIN
      SELECT TRIM(name), UPPER(TRIM(code)) INTO l_com_name, l_com_code
        FROM company WHERE id = l_com_id;
      l_com_found := TRUE;
    EXCEPTION WHEN NO_DATA_FOUND THEN
      l_com_found := FALSE;
    END;
  END IF;

  l_logo_url := CASE l_com_id
    WHEN 1 THEN c_default_logo_url
    WHEN 2 THEN c_default_logo_url
    WHEN 3 THEN c_default_logo_url
    ELSE c_default_logo_url
  END;

  IF l_loc_id IS NOT NULL THEN
    BEGIN
      SELECT CASE
               WHEN TRIM(code) IS NOT NULL AND TRIM(name) IS NOT NULL
                    AND UPPER(TRIM(code)) <> UPPER(TRIM(name))
               THEN TRIM(code) || ' - ' || TRIM(name)
               ELSE NVL(TRIM(name), TRIM(code))
             END
        INTO l_filter_loc_name FROM branch_depo WHERE id = l_loc_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_filter_loc_name := NULL;
    END;
  END IF;
  IF l_dept_id IS NOT NULL THEN
    BEGIN
      SELECT TRIM(dept_name) INTO l_filter_dept_name FROM departments WHERE id = l_dept_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_filter_dept_name := NULL;
    END;
  END IF;

  -- Scoped CSS inside printable wrapper (targets .p445 so innerHTML print preserves borders/layout)
  sys.htp.p('<div id="divToPrint">
<style>
.p445{--ink:#111;--muted:#444;--rule:#000;width:190mm;max-width:100%;margin:0 auto;padding:8px 10px 16px;background:#fff;color:var(--ink);font-family:"Segoe UI",Tahoma,Arial,sans-serif;line-height:1.25;box-sizing:border-box}
.p445 .report-header{display:flex;align-items:center;justify-content:center;gap:10px;padding:8px 0 10px;border-bottom:2px solid var(--rule);margin-bottom:8px}
.p445 .logo{width:60px;height:60px;object-fit:contain;flex-shrink:0}
.p445 .title{text-align:center}
.p445 .title h1{font-size:21px;margin:0 0 4px;font-weight:700;color:var(--ink)}
.p445 .title .subtitle{font-size:15px;font-weight:600;color:var(--ink)}
.p445 .meta-top{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:6px 14px;margin:4px 0 8px;font-size:11.5px;color:var(--ink)}
.p445 .grp-section{margin-top:14px}
.p445 .grp-section.first-grp{margin-top:2px}
.p445 .grp-meta{margin:0 0 6px;font-size:11px;line-height:1.45;color:var(--ink);page-break-after:avoid;break-after:avoid}
.p445 .grp-meta-row{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:6px 16px}
.p445 .grp-lbl{display:inline-block;min-width:78px;font-weight:700}
.p445 table.att-tbl{width:100%;border-collapse:collapse !important;border-spacing:0 !important;table-layout:fixed}
.p445 table.att-tbl th,.p445 table.att-tbl td{border:1px solid var(--rule) !important;padding:3px 4px;font-size:10px;vertical-align:middle;word-wrap:break-word;color:var(--ink)}
.p445 table.att-tbl thead th{font-size:10.5px;font-weight:700;text-align:center;line-height:1.2}
.p445 table.att-tbl thead tr:first-child th{background:#f3f3f3 !important}
.p445 table.att-tbl thead tr:nth-child(2) th{background:#f9f9f9 !important}
.p445 table.att-tbl col.c-code{width:10.5%}.p445 table.att-tbl col.c-emp{width:19%}.p445 table.att-tbl col.c-desg{width:15.5%}.p445 table.att-tbl col.c-stat{width:5.5%}.p445 table.att-tbl col.c-in,.p445 table.att-tbl col.c-out{width:8.5%}.p445 table.att-tbl col.c-late,.p445 table.att-tbl col.c-early{width:5.5%}.p445 table.att-tbl col.c-loc-in,.p445 table.att-tbl col.c-loc-out{width:10.75%}
.p445 .tc{text-align:center}.p445 .tl{text-align:left}.p445 .tr{text-align:right}.p445 .nw{white-space:nowrap}
.p445 .st-p{font-weight:700}.p445 .st-a{font-weight:700;color:#b91c1c}.p445 .st-l,.p445 .st-t{font-weight:700;color:#1d4ed8}.p445 .st-h{font-weight:700;color:#475569}
.p445 .summary-wrap{margin-top:8px;page-break-inside:avoid;break-inside:avoid}
.p445 .summary-wrap.grand-summary{margin-top:14px;padding-top:8px;border-top:1.5px solid var(--rule)}
.p445 .summary-title{font-size:11px;font-weight:700;margin-bottom:4px;color:var(--ink)}
.p445 .summary{display:grid;grid-template-columns:1fr 1fr;gap:18px;width:360px;max-width:100%}
.p445 .summary table{width:100%;border-collapse:collapse !important}
.p445 .summary td{border:1px solid var(--rule) !important;padding:3px 6px;font-size:10px;font-weight:700;color:var(--ink)}
.p445 .summary td:first-child{width:70%}
.p445 .empty-state{text-align:center;padding:22px 16px;color:var(--muted);font-size:12.5px;border:1px dashed #999;margin-top:12px}
.p445 .rpt-footer{margin-top:14px;padding-top:5px;border-top:1px solid #444;display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;font-size:10.5px;color:#222}
@media print{
  @page{size:A4 portrait;margin:10mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p445{width:100%;max-width:none;margin:0;padding:0}
  .p445 .logo{width:52px;height:52px}.p445 .title h1{font-size:18px}.p445 .title .subtitle{font-size:13.5px}
  .p445 .meta-top{font-size:10px}.p445 .grp-meta{font-size:9.5px;page-break-after:avoid;break-after:avoid}
  .p445 table.att-tbl thead{display:table-header-group}.p445 table.att-tbl tr{page-break-inside:avoid;break-inside:avoid}
  .p445 table.att-tbl th,.p445 table.att-tbl td{font-size:8.5px;padding:2px 3px;border:1px solid #000 !important;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p445 table.att-tbl thead th{font-size:9px}.p445 table.att-tbl thead tr:first-child th{background:#f3f3f3 !important}.p445 table.att-tbl thead tr:nth-child(2) th{background:#f9f9f9 !important}
  .p445 .summary td{font-size:9px;padding:2.5px 5px;border:1px solid #000 !important}.p445 .rpt-footer{font-size:9.5px}
}
</style>
<div class="p445">');

  IF l_com_id IS NULL OR NOT l_com_found THEN
    sys.htp.p('<div class="empty-state">Valid active Company (:G_COM_ID) is required to view the Daily Attendance Status report.</div></div></div>');
    RETURN;
  END IF;

  sys.htp.p(
    '<div class="report-header">' ||
    '<img class="logo" src="' || esc(l_logo_url) || '" alt="Company Logo" />' ||
    '<div class="title"><h1>' || esc(l_com_name) || '</h1>' ||
    '<div class="subtitle">Daily Attendance Status</div></div></div>'
  );

  IF l_raw_date IS NULL THEN
    sys.htp.p('<div class="empty-state">Please select a Date to generate the Daily Attendance Status report.</div></div></div>');
    RETURN;
  END IF;

  IF l_att_date IS NULL THEN
    sys.htp.p('<div class="empty-state">Invalid Date format (' || esc(l_raw_date) || '). Please select a valid date (e.g. 21-DEC-2026).</div></div></div>');
    RETURN;
  END IF;

  IF l_att_date > TRUNC(SYSDATE) THEN
    sys.htp.p('<div class="empty-state">Selected date (' ||
      TO_CHAR(l_att_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') ||
      ') is in the future. Please select today or a past date.</div></div></div>');
    RETURN;
  END IF;

  IF (TRIM(:P445_LOCATION) IS NOT NULL AND l_loc_id IS NULL)
     OR (TRIM(:P445_DEPARTMENT) IS NOT NULL AND l_dept_id IS NULL) THEN
    sys.htp.p('<div class="empty-state">Invalid Location or Department filter parameter.</div></div></div>');
    RETURN;
  END IF;

  sys.htp.p(
    '<div class="meta-top">' ||
    '<div><strong>Date</strong> : ' ||
      TO_CHAR(l_att_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || ' (' ||
      TO_CHAR(l_att_date, 'FmDay', 'NLS_DATE_LANGUAGE=ENGLISH') || ')</div>' ||
    '<div><strong>Print time</strong> : ' || esc(l_print_time) || '</div></div>'
  );

  FOR r IN (
    WITH scoped_emps AS (
      SELECT e.id AS emp_id, e.com_id, e.branch_id, e.mc_id, TRUNC(e.join_date) AS join_date,
        NVL(TRIM(e.emp_id), TO_CHAR(e.id)) AS emp_code,
        TRIM(e.f_name || CASE WHEN TRIM(e.l_name) IS NOT NULL THEN ' ' || TRIM(e.l_name) END) AS emp_name,
        NVL(TRIM(ds.designation), '-') AS designation_name,
        NVL(ds.grade, 9999) AS desig_grade, NVL(ds.sl, 9999) AS desig_sl,
        CASE WHEN TRIM(bd.code) IS NOT NULL AND TRIM(bd.name) IS NOT NULL AND UPPER(TRIM(bd.code)) <> UPPER(TRIM(bd.name))
             THEN TRIM(bd.code) || ' - ' || TRIM(bd.name)
             ELSE NVL(TRIM(bd.name), NVL(TRIM(bd.code), 'Unassigned')) END AS location_label,
        NVL(TRIM(d.dept_name), 'Unassigned') AS department_name
      FROM employees e
      LEFT JOIN branch_depo bd  ON bd.id = e.branch_id
      LEFT JOIN departments d   ON d.id  = e.dept_id
      LEFT JOIN designations ds ON ds.id = e.desig_id
      WHERE e.com_id = l_com_id AND NVL(e.status, 0) = 1
        AND (l_loc_id IS NULL OR e.branch_id = l_loc_id)
        AND (l_dept_id IS NULL OR e.dept_id = l_dept_id)
        AND (
          ((e.join_date IS NULL OR TRUNC(e.join_date) <= l_att_date)
           AND (e.sep_date IS NULL OR TRUNC(e.sep_date) >= l_att_date))
          OR EXISTS (
            SELECT 1 FROM attendance_details ad0
            WHERE ad0.emp_id = e.id AND ad0.attendance_date >= l_att_date AND ad0.attendance_date < l_att_date + 1
          )
        )
    ),
    day_att_ranked AS (
      SELECT ad.emp_id, ad.mc_id, UPPER(TRIM(ad.status)) AS att_status, ad.in_time, ad.out_time,
        TRIM(ad.late_in) AS raw_late_in, TRIM(ad.early_out) AS raw_early_out,
        TRIM(ad.in_location) AS raw_in_loc, TRIM(ad.out_location) AS raw_out_loc,
        TRIM(ad.remarks) AS remarks, NVL(ad.weekend, 0) AS weekend_flag, NVL(ad.holiday, 0) AS holiday_flag,
        ROW_NUMBER() OVER (
          PARTITION BY ad.emp_id
          ORDER BY CASE WHEN UPPER(TRIM(ad.status)) = 'P' OR ad.in_time IS NOT NULL OR ad.out_time IS NOT NULL THEN 0 ELSE 1 END,
                   CASE WHEN ad.in_time IS NOT NULL THEN 0 ELSE 1 END, ad.in_time, ad.attendance_id DESC
        ) AS rn
      FROM attendance_details ad
      JOIN scoped_emps se ON se.emp_id = ad.emp_id
      WHERE ad.attendance_date >= l_att_date AND ad.attendance_date < l_att_date + 1
    ),
    day_att AS (
      SELECT emp_id, mc_id, att_status, in_time, out_time, raw_late_in, raw_early_out,
             raw_in_loc, raw_out_loc, remarks, weekend_flag, holiday_flag
      FROM day_att_ranked WHERE rn = 1
    ),
    govt_holiday_flag AS (
      SELECT CASE WHEN EXISTS (
        SELECT 1 FROM t_holiday th
        WHERE (th.is_recurring = 0 AND TRUNC(th.holiday_date) = l_att_date)
           OR (th.is_recurring = 1 AND TO_CHAR(th.holiday_date, 'MMDD') = TO_CHAR(l_att_date, 'MMDD'))
      ) THEN 1 ELSE 0 END AS is_govt_holiday FROM dual
    ),
    scoped_branches AS (
      SELECT DISTINCT com_id, branch_id FROM scoped_emps WHERE branch_id IS NOT NULL
    ),
    branch_sched_ranked AS (
      SELECT sb.com_id, sb.branch_id, UPPER(TRIM(os.weekend1)) AS weekend1, UPPER(TRIM(os.weekend2)) AS weekend2,
        ROW_NUMBER() OVER (
          PARTITION BY sb.com_id, sb.branch_id
          ORDER BY CASE WHEN l_att_date BETWEEN TRUNC(os.schedule_start_date) AND TRUNC(os.schedule_end_date) THEN 0 ELSE 1 END,
                   TRUNC(os.schedule_end_date) DESC, TRUNC(os.schedule_start_date) DESC
        ) AS rn
      FROM scoped_branches sb
      JOIN office_schedule os ON os.com_id = sb.com_id AND os.location_id = sb.branch_id AND TRUNC(os.schedule_start_date) <= l_att_date
    ),
    branch_weekends AS (
      SELECT com_id, branch_id FROM branch_sched_ranked
      WHERE rn = 1 AND (UPPER(TRIM(TO_CHAR(l_att_date, 'DAY', 'NLS_DATE_LANGUAGE=ENGLISH'))) = weekend1
                     OR UPPER(TRIM(TO_CHAR(l_att_date, 'DAY', 'NLS_DATE_LANGUAGE=ENGLISH'))) = weekend2)
    ),
    day_leaves AS (
      SELECT DISTINCT lr.empid AS emp_id
      FROM leave_request lr
      JOIN scoped_emps se ON se.emp_id = lr.empid
      LEFT JOIN leave_types lt ON TO_CHAR(lt.lt_id) = TRIM(lr.leave_type)
      WHERE UPPER(TRIM(lr.leave_status)) IN ('A', 'APPROVED')
        AND UPPER(TRIM(COALESCE(lt.short_code, lr.leave_type, '#'))) <> 'EC'
        AND l_att_date BETWEEN TRUNC(lr.l_start_date) AND TRUNC(lr.l_end_date)
      UNION
      SELECT DISTINCT lc.empid AS emp_id
      FROM leave_consumption lc
      JOIN scoped_emps se ON se.emp_id = lc.empid
      JOIN leave_types lt ON lt.lt_id = lc.leave_type_id
      WHERE lc.leave_id IS NULL AND UPPER(TRIM(lt.short_code)) <> 'EC'
        AND l_att_date BETWEEN TRUNC(NVL(lc.start_date, lc.consumption_date))
                           AND TRUNC(NVL(lc.end_date, NVL(lc.start_date, lc.consumption_date)))
    ),
    day_tours AS (
      SELECT DISTINCT tr.empid AS emp_id
      FROM tour_req tr JOIN scoped_emps se ON se.emp_id = tr.empid
      WHERE UPPER(TRIM(tr.tour_status)) IN ('A', 'APPROVED')
        AND l_att_date BETWEEN TRUNC(tr.t_start_date) AND TRUNC(tr.t_end_date)
    ),
    classified AS (
      SELECT se.emp_id, se.emp_code, se.emp_name, se.designation_name, se.desig_grade, se.desig_sl,
        se.join_date, se.location_label, se.department_name,
        CASE
          WHEN a.att_status = 'P' OR a.in_time IS NOT NULL OR a.out_time IS NOT NULL THEN 'P'
          WHEN a.att_status IN ('W', 'G', 'H') THEN a.att_status
          WHEN NVL(a.holiday_flag, 0) = 1 THEN 'G'
          WHEN NVL(a.weekend_flag, 0) = 1 THEN 'W'
          WHEN a.emp_id IS NULL AND gh.is_govt_holiday = 1 THEN 'G'
          WHEN a.emp_id IS NULL AND bw.branch_id IS NOT NULL THEN 'W'
          WHEN a.att_status IN ('T', 'TR', 'TOUR') OR dt.emp_id IS NOT NULL THEN 'T'
          WHEN a.att_status IN ('L', 'LV', 'LEAVE') OR dl.emp_id IS NOT NULL THEN 'L'
          ELSE 'A'
        END AS final_status,
        CASE WHEN a.in_time  IS NOT NULL THEN TO_CHAR(a.in_time,  'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH') END AS punch_in,
        CASE WHEN a.out_time IS NOT NULL THEN TO_CHAR(a.out_time, 'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH') END AS punch_out,
        CASE WHEN (a.att_status = 'P' OR a.in_time IS NOT NULL OR a.out_time IS NOT NULL)
              AND NVL(a.weekend_flag, 0) = 0 AND NVL(a.holiday_flag, 0) = 0
              AND NVL(a.remarks, '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
              AND a.raw_late_in IS NOT NULL AND a.raw_late_in <> '0'
             THEN CASE
                    WHEN REGEXP_LIKE(a.raw_late_in, '^[0-9]+(\.[0-9]+)?$') THEN TO_NUMBER(a.raw_late_in)
                    WHEN REGEXP_LIKE(a.raw_late_in, '^[0-9]+:[0-9]{1,2}$')
                    THEN TO_NUMBER(REGEXP_SUBSTR(a.raw_late_in, '^[0-9]+')) * 60 + TO_NUMBER(REGEXP_SUBSTR(a.raw_late_in, '[0-9]+$'))
                    ELSE 0
                  END ELSE 0 END AS late_mins,
        CASE WHEN (a.att_status = 'P' OR a.in_time IS NOT NULL OR a.out_time IS NOT NULL)
              AND NVL(a.weekend_flag, 0) = 0 AND NVL(a.holiday_flag, 0) = 0
              AND NVL(a.remarks, '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
              AND a.raw_early_out IS NOT NULL AND a.raw_early_out <> '0'
             THEN CASE
                    WHEN REGEXP_LIKE(a.raw_early_out, '^[0-9]+(\.[0-9]+)?$') THEN TO_NUMBER(a.raw_early_out)
                    WHEN REGEXP_LIKE(a.raw_early_out, '^[0-9]+:[0-9]{1,2}$')
                    THEN TO_NUMBER(REGEXP_SUBSTR(a.raw_early_out, '^[0-9]+')) * 60 + TO_NUMBER(REGEXP_SUBSTR(a.raw_early_out, '[0-9]+$'))
                    ELSE 0
                  END ELSE 0 END AS early_mins,
        a.raw_late_in, a.raw_early_out,
        COALESCE(TRIM(din.detail), NULLIF(a.raw_in_loc, '0'),
          CASE WHEN a.in_time IS NOT NULL AND NVL(a.mc_id, se.mc_id) IS NOT NULL THEN
            (SELECT MAX(TRIM(d1.detail)) FROM att_mcdata m1 JOIN att_devices d1 ON d1.id = m1.device_id
             WHERE m1.userid = NVL(a.mc_id, se.mc_id) AND m1.atttime = a.in_time) END) AS in_loc_disp,
        COALESCE(TRIM(dout.detail), NULLIF(a.raw_out_loc, '0'),
          CASE WHEN a.out_time IS NOT NULL AND NVL(a.mc_id, se.mc_id) IS NOT NULL THEN
            (SELECT MAX(TRIM(d2.detail)) FROM att_mcdata m2 JOIN att_devices d2 ON d2.id = m2.device_id
             WHERE m2.userid = NVL(a.mc_id, se.mc_id) AND m2.atttime = a.out_time) END) AS out_loc_disp
      FROM scoped_emps se
      CROSS JOIN govt_holiday_flag gh
      LEFT JOIN day_att a          ON a.emp_id = se.emp_id
      LEFT JOIN att_devices din    ON TO_CHAR(din.id)  = a.raw_in_loc
      LEFT JOIN att_devices dout   ON TO_CHAR(dout.id) = a.raw_out_loc
      LEFT JOIN branch_weekends bw ON bw.com_id = se.com_id AND bw.branch_id = se.branch_id
      LEFT JOIN day_tours dt       ON dt.emp_id = se.emp_id
      LEFT JOIN day_leaves dl      ON dl.emp_id = se.emp_id
    )
    SELECT emp_id, emp_code, emp_name, designation_name, location_label, department_name,
      final_status, punch_in, punch_out, late_mins, early_mins,
      CASE WHEN late_mins  > 0 THEN raw_late_in   END AS late_disp,
      CASE WHEN early_mins > 0 THEN raw_early_out END AS early_disp,
      in_loc_disp, out_loc_disp
    FROM classified
    ORDER BY UPPER(location_label), UPPER(department_name), desig_grade, desig_sl, join_date NULLS LAST, emp_code
  ) LOOP
    -- Start a new Location + Department section whenever group changes
    IF l_curr_loc IS NULL OR l_curr_loc <> r.location_label
       OR l_curr_dept IS NULL OR l_curr_dept <> r.department_name THEN
      close_current_group;
      l_group_count := l_group_count + 1;
      l_curr_loc    := r.location_label;
      l_curr_dept   := r.department_name;

      sys.htp.p(
        '<div class="grp-section' || CASE WHEN l_group_count = 1 THEN ' first-grp' ELSE '' END || '">' ||
        '<div class="grp-meta">' ||
        '<div class="grp-meta-row"><div><span class="grp-lbl">Location:</span> ' || esc(r.location_label) || '</div></div>' ||
        '<div class="grp-meta-row"><div><span class="grp-lbl">Department:</span> ' || esc(r.department_name) || '</div>' ||
        CASE WHEN l_section_disp IS NOT NULL THEN '<div><strong>Section :</strong> ' || esc(l_section_disp) || '</div>' ELSE '' END ||
        '</div></div>'
      );
      sys.htp.p(c_tbl_head);
      l_group_open := TRUE;
    END IF;

    l_grp_total := l_grp_total + 1;
    l_tot_total := l_tot_total + 1;

    IF r.final_status = 'P' THEN
      l_grp_present := l_grp_present + 1; l_tot_present := l_tot_present + 1; l_stat_cls := 'st-p';
    ELSIF r.final_status = 'A' THEN
      l_grp_absent  := l_grp_absent  + 1; l_tot_absent  := l_tot_absent  + 1; l_stat_cls := 'st-a';
    ELSIF r.final_status = 'L' THEN
      l_grp_leave   := l_grp_leave   + 1; l_tot_leave   := l_tot_leave   + 1; l_stat_cls := 'st-l';
    ELSIF r.final_status = 'T' THEN
      l_grp_tour    := l_grp_tour    + 1; l_tot_tour    := l_tot_tour    + 1; l_stat_cls := 'st-t';
    ELSE
      l_grp_holiday := l_grp_holiday + 1; l_tot_holiday := l_tot_holiday + 1; l_stat_cls := 'st-h';
    END IF;

    IF NVL(r.late_mins, 0) > 0 THEN
      l_grp_late := l_grp_late + 1; l_tot_late := l_tot_late + 1;
    END IF;
    IF NVL(r.early_mins, 0) > 0 THEN
      l_grp_early := l_grp_early + 1; l_tot_early := l_tot_early + 1;
    END IF;

    sys.htp.p(
      '<tr>' ||
      '<td class="tc nw">' || esc(r.emp_code) || '</td>' ||
      '<td class="tl">'    || esc(r.emp_name) || '</td>' ||
      '<td class="tl">'    || esc(r.designation_name) || '</td>' ||
      '<td class="tc ' || l_stat_cls || '">' || esc(r.final_status) || '</td>' ||
      '<td class="tc nw">' || esc(r.punch_in) || '</td>' ||
      '<td class="tc nw">' || esc(r.punch_out) || '</td>' ||
      '<td class="tc nw">' || esc(r.late_disp) || '</td>' ||
      '<td class="tc nw">' || esc(r.early_disp) || '</td>' ||
      '<td class="tl">'    || esc(r.in_loc_disp) || '</td>' ||
      '<td class="tl">'    || esc(r.out_loc_disp) || '</td></tr>'
    );
  END LOOP;

  close_current_group;

  IF l_group_count > 1 THEN
    render_summary('Overall Summary (' || fmt_int(l_group_count) || ' Groups)',
                   l_tot_total, l_tot_present, l_tot_late, l_tot_early,
                   l_tot_absent, l_tot_tour, l_tot_leave, l_tot_holiday, TRUE);
  END IF;

  IF l_tot_total = 0 THEN
    IF l_filter_loc_name IS NOT NULL OR l_filter_dept_name IS NOT NULL THEN
      sys.htp.p('<div class="grp-meta">' ||
        CASE WHEN l_filter_loc_name  IS NOT NULL THEN '<div><span class="grp-lbl">Location:</span> '   || esc(l_filter_loc_name)  || '</div>' ELSE '' END ||
        CASE WHEN l_filter_dept_name IS NOT NULL THEN '<div><span class="grp-lbl">Department:</span> ' || esc(l_filter_dept_name) || '</div>' ELSE '' END ||
        '</div>');
    END IF;
    sys.htp.p('<div class="empty-state">No attendance records found for the selected date and filters.</div>');
  END IF;

  sys.htp.p(
    '<div class="rpt-footer">' ||
    '<div>Total Employees: ' || fmt_int(l_tot_total) || '</div>' ||
    '<div>Company: ' || esc(NVL(l_com_code, l_com_name)) || '</div></div></div></div>'
  );
END;
