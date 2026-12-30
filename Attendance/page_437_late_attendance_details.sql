-- ============================================================================
-- Oracle APEX Page 437 - Employee Wise Late Attendance Details Report
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Parameters / Bind Variables:
--   :P437_EMPLOYEE   (required) - Numeric EMPLOYEES.ID (matches V_EMP.EMP_ID)
--   :P437_FROM_DATE  (optional) - From Date filter (DD-MON-YYYY / YYYY-MM-DD / etc.)
--   :P437_TO_DATE    (optional) - To Date filter (DD-MON-YYYY / YYYY-MM-DD / etc.)
--   :G_COM_ID        (optional) - Active Company ID; falls back to EMPLOYEES.COM_ID
--   :PRINT_TIME      (optional) - Formatted print timestamp; falls back to SYSDATE
--
-- Data Sources (HRMS schema):
--   - COMPANY, V_EMP, EMPLOYEES, DEPARTMENTS, DESIGNATIONS
--   - ATTENDANCE_DETAILS (Detail rows where Late IN > 0 after 10-min grace exclusion)
--   - T_HOLIDAY, OFFICE_SCHEDULE, LEAVE_REQUEST, LEAVE_CONSUMPTION, TOUR_REQ
--     (Period-wide Attendance Summary: Present, Leave, Absent, Tour, Late IN, Early Out)
--
-- Grace Time Rule:
--   - 10-minute grace time is excluded from Late IN calculation (<= 10 min -> 0;
--     > 10 min -> full late minutes, matching HRMS.P_ATT_UPDATE_DETAILS).
--   - Detail table displays only working days with effective Late IN > 0.
--   - Attendance Summary totals reflect the full selected period and guarantee
--     Total Late IN equals the rendered late detail row count.
-- ============================================================================
DECLARE
  l_emp_id           NUMBER;
  l_g_com_id         NUMBER;
  l_com_id           NUMBER;
  l_raw_from         VARCHAR2(40);
  l_raw_to           VARCHAR2(40);
  l_from_date        DATE;
  l_to_date          DATE;
  l_eff_from         DATE;
  l_eff_to           DATE;
  l_min_att_date     DATE;
  l_max_att_date     DATE;
  l_print_time       VARCHAR2(100);
  l_period_disp      VARCHAR2(120);

  -- Company header & logo
  l_com_name         VARCHAR2(200);
  l_logo_url         VARCHAR2(500);
  c_default_logo_url CONSTANT VARCHAR2(500) :=
    'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png';

  -- Employee header & scope fields
  l_emp_found        BOOLEAN := FALSE;
  l_emp_com_id       NUMBER;
  l_emp_branch_id    NUMBER;
  l_emp_join_date    DATE;
  l_emp_sep_date     DATE;
  l_ipi              VARCHAR2(100);
  l_fullname         VARCHAR2(200);
  l_designation      VARCHAR2(200);
  l_department       VARCHAR2(200);

  -- Period Attendance Summary counters
  l_tot_present      PLS_INTEGER := 0;
  l_tot_leave        PLS_INTEGER := 0;
  l_tot_absent       PLS_INTEGER := 0;
  l_tot_tour         PLS_INTEGER := 0;
  l_tot_late         PLS_INTEGER := 0;
  l_tot_early        PLS_INTEGER := 0;
  l_late_rows        PLS_INTEGER := 0;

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
BEGIN
  l_print_time := NVL(
    TRIM(:PRINT_TIME),
    TO_CHAR(SYSDATE, 'DD-MON-RR  HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
  );

  -- Parse optional session Company ID (:G_COM_ID)
  IF TRIM(:G_COM_ID) IS NOT NULL AND REGEXP_LIKE(TRIM(:G_COM_ID), '^[0-9]+$') THEN
    l_g_com_id := TO_NUMBER(TRIM(:G_COM_ID));
  END IF;

  -- Parse required Employee ID (:P437_EMPLOYEE)
  IF TRIM(:P437_EMPLOYEE) IS NOT NULL AND REGEXP_LIKE(TRIM(:P437_EMPLOYEE), '^[0-9]+$') THEN
    l_emp_id := TO_NUMBER(TRIM(:P437_EMPLOYEE));
  END IF;

  -- Parse optional Date Range (:P437_FROM_DATE, :P437_TO_DATE)
  l_raw_from := TRIM(:P437_FROM_DATE);
  l_raw_to   := TRIM(:P437_TO_DATE);

  IF l_g_com_id IS NOT NULL THEN
    BEGIN
      SELECT TRIM(name) INTO l_com_name FROM company WHERE id = l_g_com_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_com_name := NULL;
    END;
  END IF;

  -- Load Employee Details when selected (scoped to :G_COM_ID when set)
  IF l_emp_id IS NOT NULL THEN
    FOR e IN (
      SELECT e.com_id,
             e.branch_id,
             TRUNC(e.join_date) AS join_date,
             TRUNC(e.sep_date)  AS sep_date,
             NVL(TRIM(v.ipi), NVL(TRIM(e.emp_id), TO_CHAR(e.id))) AS ipi,
             NVL(TRIM(v.fullname),
                 TRIM(e.f_name || CASE WHEN TRIM(e.l_name) IS NOT NULL THEN ' ' || TRIM(e.l_name) END)) AS fullname,
             NVL(TRIM(v.department), NVL(TRIM(d.dept_name), '-')) AS department,
             NVL(TRIM(v.designation), NVL(TRIM(ds.designation), '-')) AS designation
        FROM employees e
        LEFT JOIN v_emp v         ON v.emp_id = e.id
        LEFT JOIN departments d   ON d.id     = e.dept_id
        LEFT JOIN designations ds ON ds.id    = e.desig_id
       WHERE e.id = l_emp_id
         AND (l_g_com_id IS NULL OR e.com_id = l_g_com_id)
    ) LOOP
      l_emp_found     := TRUE;
      l_emp_com_id    := e.com_id;
      l_emp_branch_id := e.branch_id;
      l_emp_join_date := e.join_date;
      l_emp_sep_date  := e.sep_date;
      l_ipi           := e.ipi;
      l_fullname      := e.fullname;
      l_department    := e.department;
      l_designation   := e.designation;
    END LOOP;
  END IF;

  l_com_id := NVL(l_g_com_id, l_emp_com_id);
  IF l_com_name IS NULL AND l_com_id IS NOT NULL THEN
    BEGIN
      SELECT TRIM(name) INTO l_com_name FROM company WHERE id = l_com_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_com_name := NULL;
    END;
  END IF;

  l_logo_url := CASE l_com_id
    WHEN 1 THEN c_default_logo_url
    WHEN 2 THEN c_default_logo_url
    WHEN 3 THEN c_default_logo_url
    ELSE c_default_logo_url
  END;

  -- --------------------------------------------------------------------------
  -- Styles & Outer Printable Wrapper (#divToPrint)
  -- CSS targets .p437 (never #divToPrint) so innerHTML printing keeps borders.
  -- --------------------------------------------------------------------------
  sys.htp.p('<div id="divToPrint">
<style>
.p437{--border:#000;--muted:#444;--bg:#fff;--ink:#000;width:960px;max-width:100%;margin:0 auto;padding:8px 14px 18px;background:var(--bg);color:var(--ink);font-family:Arial,Helvetica,sans-serif;line-height:1.3;box-sizing:border-box}
.p437 .report-header{display:flex;align-items:center;justify-content:center;gap:10px;padding:8px 0 10px;border-bottom:2px solid var(--border);margin-bottom:8px}
.p437 .logo{width:60px;height:60px;object-fit:contain;flex-shrink:0}
.p437 .title{text-align:center}
.p437 .title h1{font-size:21px;font-weight:700;margin:0 0 6px;color:var(--ink)}
.p437 .title .subtitle{font-size:15px;font-weight:600;color:var(--ink)}
.p437 .meta{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:8px;margin:4px 0 8px;font-size:12px;color:var(--ink)}
.p437 .info{display:grid;grid-template-columns:1fr 1fr;gap:5px 22px;padding:10px 12px;border:1.5px solid var(--border);border-bottom:none;background:#fff;font-size:13px;page-break-after:avoid;break-after:avoid}
.p437 .info-row{display:flex;gap:8px;align-items:flex-start}
.p437 .info-lbl{min-width:118px;font-weight:600;color:var(--ink);flex-shrink:0}
.p437 .info-val{color:var(--ink);word-break:break-word}
.p437 table.att-tbl{width:100%;border-collapse:collapse !important;border-spacing:0 !important;border:1.5px solid var(--border) !important;table-layout:fixed}
.p437 table.att-tbl th,.p437 table.att-tbl td{border:1px solid var(--border) !important;padding:4px 5px;vertical-align:middle;word-wrap:break-word;color:var(--ink)}
.p437 table.att-tbl thead th{font-size:12.5px;font-weight:700;text-align:center;line-height:1.25;background:#f5f5f5 !important;padding:5px 4px}
.p437 table.att-tbl tbody td{font-size:12px}
.p437 table.att-tbl col.c-date{width:12%}
.p437 table.att-tbl col.c-day{width:11%}
.p437 table.att-tbl col.c-stat{width:6.5%}
.p437 table.att-tbl col.c-in,.p437 table.att-tbl col.c-out{width:10%}
.p437 table.att-tbl col.c-late,.p437 table.att-tbl col.c-early{width:7.5%}
.p437 table.att-tbl col.c-duty{width:9.5%}
.p437 table.att-tbl col.c-rem{width:26%}
.p437 .tc{text-align:center}.p437 .tl{text-align:left}.p437 .nw{white-space:nowrap}
.p437 td.empty-cell{text-align:center;padding:14px 8px;color:var(--muted);font-style:italic}
.p437 .att-summary{margin-top:16px;page-break-inside:avoid;break-inside:avoid}
.p437 .att-summary-title{font-size:13.5px;font-weight:600;margin:0 0 6px;color:var(--ink)}
.p437 .att-summary-grid{display:grid;grid-template-columns:230px 230px;gap:4px 48px;max-width:100%}
.p437 .sum-col{display:flex;flex-direction:column;gap:4px}
.p437 .sum-item{display:flex;align-items:center;justify-content:space-between;gap:10px;font-size:13px}
.p437 .sum-lbl{color:var(--ink);padding-left:6px}
.p437 .sum-box{min-width:46px;padding:2px 8px;border:1px solid var(--border);text-align:center;font-weight:600;background:#fff;box-sizing:border-box}
.p437 .empty-state{text-align:center;padding:24px 16px;color:var(--muted);font-size:13px;border:1px dashed #999;margin-top:12px}
@media print{
  @page{size:A4 portrait;margin:10mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p437{width:100%;max-width:none;margin:0;padding:0}
  .p437 .logo{width:52px;height:52px}
  .p437 .title h1{font-size:18px}
  .p437 .title .subtitle{font-size:13.5px}
  .p437 .meta{font-size:10.5px}
  .p437 .info{padding:8px 10px;font-size:11px;border:1.5px solid #000 !important;border-bottom:none !important;page-break-after:avoid;break-after:avoid}
  .p437 table.att-tbl thead{display:table-header-group}
  .p437 table.att-tbl tr{page-break-inside:avoid;break-inside:avoid}
  .p437 table.att-tbl th,.p437 table.att-tbl td{border:1px solid #000 !important;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p437 table.att-tbl thead th{font-size:10.5px;padding:4px 3px;background:#f5f5f5 !important}
  .p437 table.att-tbl tbody td{font-size:10px;padding:3px 4px}
  .p437 .att-summary{margin-top:12px}
  .p437 .att-summary-title,.p437 .sum-item{font-size:11px}
  .p437 .sum-box{border:1px solid #000 !important;padding:1.5px 6px}
}
</style>
<div class="page p437">
  <div class="report-header">
    <img class="logo" src="' || esc(l_logo_url) || '" alt="Company Logo" />
    <div class="title">' ||
      CASE WHEN l_com_name IS NOT NULL THEN '<h1>' || esc(l_com_name) || '</h1>' ELSE '' END || '
      <div class="subtitle">Late Attendance Details</div>
    </div>
  </div>');

  -- Validate required Employee selection (:P437_EMPLOYEE)
  IF TRIM(:P437_EMPLOYEE) IS NULL THEN
    sys.htp.p('  <div class="empty-state">Please select an Employee to view the Late Attendance Details report.</div></div></div>');
    RETURN;
  END IF;

  IF l_emp_id IS NULL THEN
    sys.htp.p('  <div class="empty-state">Invalid Employee parameter. Please select a valid Employee.</div></div></div>');
    RETURN;
  END IF;

  -- Validate optional Date Range (:P437_FROM_DATE, :P437_TO_DATE)
  l_from_date := parse_date(l_raw_from);
  l_to_date   := parse_date(l_raw_to);

  IF (l_raw_from IS NOT NULL AND l_from_date IS NULL)
     OR (l_raw_to IS NOT NULL AND l_to_date IS NULL) THEN
    sys.htp.p('  <div class="empty-state">Invalid From Date or To Date format. Please select valid dates (e.g. 01-AUG-2026).</div></div></div>');
    RETURN;
  END IF;

  IF l_from_date IS NOT NULL AND l_to_date IS NOT NULL AND l_from_date > l_to_date THEN
    sys.htp.p('  <div class="empty-state">From Date cannot be greater than To Date.</div></div></div>');
    RETURN;
  END IF;

  IF l_from_date IS NOT NULL AND l_from_date > TRUNC(SYSDATE) THEN
    sys.htp.p('  <div class="empty-state">Selected From Date (' ||
      TO_CHAR(l_from_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') ||
      ') is in the future. Please select today or a past date.</div></div></div>');
    RETURN;
  END IF;

  IF NOT l_emp_found THEN
    sys.htp.p('  <div class="empty-state">No employee record found for the selected Employee.</div></div></div>');
    RETURN;
  END IF;

  -- Resolve effective calculation window (never extend past today)
  IF l_from_date IS NOT NULL AND l_to_date IS NOT NULL THEN
    l_eff_from := l_from_date;
    l_eff_to   := LEAST(l_to_date, TRUNC(SYSDATE));
  ELSIF l_from_date IS NOT NULL THEN
    l_eff_from := l_from_date;
    l_eff_to   := TRUNC(SYSDATE);
  ELSE
    SELECT MIN(TRUNC(ad.attendance_date)), MAX(TRUNC(ad.attendance_date))
      INTO l_min_att_date, l_max_att_date
      FROM attendance_details ad
     WHERE ad.emp_id = l_emp_id
       AND (l_com_id IS NULL OR ad.com_id IS NULL OR ad.com_id = l_com_id)
       AND ad.attendance_date < LEAST(NVL(l_to_date, TRUNC(SYSDATE)), TRUNC(SYSDATE)) + 1;

    l_eff_from := l_min_att_date;
    l_eff_to   := LEAST(NVL(l_to_date, NVL(l_max_att_date, TRUNC(SYSDATE))), TRUNC(SYSDATE));
  END IF;

  l_period_disp := CASE
    WHEN l_from_date IS NOT NULL AND l_to_date IS NOT NULL THEN
      TO_CHAR(l_from_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || ' &nbsp;to&nbsp; ' ||
      TO_CHAR(l_to_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')
    WHEN l_from_date IS NOT NULL THEN
      'From ' || TO_CHAR(l_from_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') ||
      ' &nbsp;to&nbsp; ' || TO_CHAR(l_eff_to, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')
    WHEN l_to_date IS NOT NULL THEN
      'Up to ' || TO_CHAR(l_to_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')
    ELSE
      'All Dates'
  END;

  -- Date Range & Print Time Meta Bar
  sys.htp.p('
  <div class="meta">
    <div><strong>Date</strong> : &nbsp;' || l_period_disp || '</div>
    <div><strong>Print time</strong> : &nbsp;' || esc(l_print_time) || '</div>
  </div>

  <div class="info">
    <div class="info-row"><span class="info-lbl">EmployeeCode:</span><span class="info-val">' || esc(l_ipi) || '</span></div>
    <div class="info-row"><span class="info-lbl">Designation:</span><span class="info-val">' || esc(l_designation) || '</span></div>
    <div class="info-row"><span class="info-lbl">Employee Name:</span><span class="info-val">' || esc(l_fullname) || '</span></div>
    <div class="info-row"><span class="info-lbl">Department:</span><span class="info-val">' || esc(l_department) || '</span></div>
  </div>

  <table class="att-tbl">
    <colgroup>
      <col class="c-date"><col class="c-day"><col class="c-stat">
      <col class="c-in"><col class="c-out">
      <col class="c-late"><col class="c-early">
      <col class="c-duty"><col class="c-rem">
    </colgroup>
    <thead>
      <tr>
        <th>Date</th>
        <th>Day</th>
        <th>Status</th>
        <th>In<br/>time</th>
        <th>Out<br/>time</th>
        <th>Late<br/>IN</th>
        <th>Early<br/>OUT</th>
        <th>Duty<br/>Hours</th>
        <th>Remarks</th>
      </tr>
    </thead>
    <tbody>');

  -- --------------------------------------------------------------------------
  -- Single-Scan Period Classification & Late Attendance Detail Rows
  -- Accumulates full-period Attendance Summary while printing only Late IN > 0
  -- (with 10-minute grace time excluded: <= 10 min treated as 0).
  -- --------------------------------------------------------------------------
  IF l_eff_from IS NOT NULL AND l_eff_to IS NOT NULL AND l_eff_from <= l_eff_to THEN
    FOR x IN (
      WITH period_dates (cal_date) AS (
        SELECT l_eff_from FROM dual
        UNION ALL
        SELECT cal_date + 1
          FROM period_dates
         WHERE cal_date < l_eff_to
      ),
      att_ranked AS (
        SELECT TRUNC(ad.attendance_date) AS att_date,
               UPPER(TRIM(ad.status)) AS att_status,
               ad.in_time,
               ad.out_time,
               ad.regular_in_time,
               TRIM(ad.late_in) AS raw_late_in,
               TRIM(ad.early_out) AS raw_early_out,
               TRIM(ad.duty_hours) AS raw_duty_hours,
               TRIM(ad.remarks) AS remarks,
               NVL(ad.weekend, 0) AS weekend_flag,
               NVL(ad.holiday, 0) AS holiday_flag,
               ROW_NUMBER() OVER (
                 PARTITION BY TRUNC(ad.attendance_date)
                 ORDER BY CASE WHEN UPPER(TRIM(ad.status)) = 'P' OR ad.in_time IS NOT NULL OR ad.out_time IS NOT NULL THEN 0 ELSE 1 END,
                          CASE WHEN ad.in_time IS NOT NULL THEN 0 ELSE 1 END,
                          ad.in_time,
                          ad.attendance_id DESC
               ) AS rn
          FROM attendance_details ad
         WHERE ad.emp_id = l_emp_id
           AND (l_com_id IS NULL OR ad.com_id IS NULL OR ad.com_id = l_com_id)
           AND ad.attendance_date >= l_eff_from
           AND ad.attendance_date <  l_eff_to + 1
      ),
      day_att AS (
        SELECT att_date, att_status, in_time, out_time, regular_in_time,
               raw_late_in, raw_early_out, raw_duty_hours, remarks,
               weekend_flag, holiday_flag
          FROM att_ranked
         WHERE rn = 1
      ),
      govt_holidays AS (
        SELECT pd.cal_date
          FROM period_dates pd
         WHERE EXISTS (
           SELECT 1
             FROM t_holiday th
            WHERE (th.is_recurring = 0 AND TRUNC(th.holiday_date) = pd.cal_date)
               OR (th.is_recurring = 1 AND TO_CHAR(th.holiday_date, 'MMDD') = TO_CHAR(pd.cal_date, 'MMDD'))
         )
      ),
      sched_ranked AS (
        SELECT pd.cal_date,
               UPPER(TRIM(os.weekend1)) AS weekend1,
               UPPER(TRIM(os.weekend2)) AS weekend2,
               ROW_NUMBER() OVER (
                 PARTITION BY pd.cal_date
                 ORDER BY CASE WHEN pd.cal_date BETWEEN TRUNC(os.schedule_start_date) AND TRUNC(os.schedule_end_date) THEN 0 ELSE 1 END,
                          TRUNC(os.schedule_end_date) DESC,
                          TRUNC(os.schedule_start_date) DESC
               ) AS rn
          FROM period_dates pd
          JOIN office_schedule os
            ON os.com_id      = l_emp_com_id
           AND os.location_id = l_emp_branch_id
           AND TRUNC(os.schedule_start_date) <= pd.cal_date
      ),
      emp_weekends AS (
        SELECT cal_date
          FROM sched_ranked
         WHERE rn = 1
           AND (UPPER(TRIM(TO_CHAR(cal_date, 'DAY', 'NLS_DATE_LANGUAGE=ENGLISH'))) = weekend1
             OR UPPER(TRIM(TO_CHAR(cal_date, 'DAY', 'NLS_DATE_LANGUAGE=ENGLISH'))) = weekend2)
      ),
      emp_leaves AS (
        SELECT TRUNC(lr.l_start_date) AS start_dt,
               TRUNC(lr.l_end_date)   AS end_dt
          FROM leave_request lr
          LEFT JOIN leave_types lt ON TO_CHAR(lt.lt_id) = TRIM(lr.leave_type)
         WHERE lr.empid = l_emp_id
           AND UPPER(TRIM(lr.leave_status)) IN ('A', 'APPROVED')
           AND UPPER(TRIM(COALESCE(lt.short_code, lr.leave_type, '#'))) <> 'EC'
           AND TRUNC(lr.l_start_date) <= l_eff_to
           AND TRUNC(lr.l_end_date)   >= l_eff_from
        UNION ALL
        SELECT TRUNC(NVL(lc.start_date, lc.consumption_date)) AS start_dt,
               TRUNC(NVL(lc.end_date, NVL(lc.start_date, lc.consumption_date))) AS end_dt
          FROM leave_consumption lc
          JOIN leave_types lt ON lt.lt_id = lc.leave_type_id
         WHERE lc.empid = l_emp_id
           AND lc.leave_id IS NULL
           AND UPPER(TRIM(lt.short_code)) <> 'EC'
           AND TRUNC(NVL(lc.start_date, lc.consumption_date)) <= l_eff_to
           AND TRUNC(NVL(lc.end_date, NVL(lc.start_date, lc.consumption_date))) >= l_eff_from
      ),
      emp_tours AS (
        SELECT TRUNC(tr.t_start_date) AS start_dt,
               TRUNC(tr.t_end_date)   AS end_dt
          FROM tour_req tr
         WHERE tr.empid = l_emp_id
           AND UPPER(TRIM(tr.tour_status)) IN ('A', 'APPROVED')
           AND TRUNC(tr.t_start_date) <= l_eff_to
           AND TRUNC(tr.t_end_date)   >= l_eff_from
      ),
      classified AS (
        SELECT pd.cal_date AS att_date,
               CASE
                 WHEN a.att_status = 'P' OR a.in_time IS NOT NULL OR a.out_time IS NOT NULL THEN 'P'
                 WHEN a.att_status IN ('W', 'G', 'H') OR NVL(a.holiday_flag, 0) = 1 OR NVL(a.weekend_flag, 0) = 1 THEN 'H'
                 WHEN a.att_date IS NULL AND (gh.cal_date IS NOT NULL OR ew.cal_date IS NOT NULL) THEN 'H'
                 WHEN a.att_status IN ('T', 'TR', 'TOUR')
                   OR EXISTS (SELECT 1 FROM emp_tours et WHERE pd.cal_date BETWEEN et.start_dt AND et.end_dt) THEN 'T'
                 WHEN a.att_status IN ('L', 'LV', 'LEAVE')
                   OR EXISTS (SELECT 1 FROM emp_leaves el WHERE pd.cal_date BETWEEN el.start_dt AND el.end_dt) THEN 'L'
                 ELSE 'A'
               END AS day_cat,
               a.in_time,
               a.out_time,
               a.raw_duty_hours,
               a.remarks,
               CASE
                 WHEN (a.att_status = 'P' OR a.in_time IS NOT NULL OR a.out_time IS NOT NULL)
                  AND NVL(a.weekend_flag, 0) = 0
                  AND NVL(a.holiday_flag, 0) = 0
                  AND NVL(a.remarks, '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
                 THEN CASE
                        WHEN a.raw_late_in IS NOT NULL THEN
                          CASE
                            WHEN REGEXP_LIKE(a.raw_late_in, '^[0-9]+(\.[0-9]+)?$')
                            THEN ROUND(TO_NUMBER(a.raw_late_in))
                            WHEN REGEXP_LIKE(a.raw_late_in, '^[0-9]+:[0-9]{1,2}$')
                            THEN TO_NUMBER(REGEXP_SUBSTR(a.raw_late_in, '^[0-9]+')) * 60
                               + TO_NUMBER(REGEXP_SUBSTR(a.raw_late_in, '[0-9]+$'))
                            ELSE 0
                          END
                        WHEN a.in_time IS NOT NULL AND a.regular_in_time IS NOT NULL
                        THEN GREATEST(ROUND((CAST(a.in_time AS DATE) - CAST(a.regular_in_time AS DATE)) * 1440), 0)
                        ELSE 0
                      END
                 ELSE 0
               END AS parsed_late_mins,
               CASE
                 WHEN (a.att_status = 'P' OR a.in_time IS NOT NULL OR a.out_time IS NOT NULL)
                  AND NVL(a.weekend_flag, 0) = 0
                  AND NVL(a.holiday_flag, 0) = 0
                  AND NVL(a.remarks, '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
                  AND a.raw_early_out IS NOT NULL
                  AND a.raw_early_out <> '0'
                 THEN CASE
                        WHEN REGEXP_LIKE(a.raw_early_out, '^[0-9]+(\.[0-9]+)?$')
                        THEN ROUND(TO_NUMBER(a.raw_early_out))
                        WHEN REGEXP_LIKE(a.raw_early_out, '^[0-9]+:[0-9]{1,2}$')
                        THEN TO_NUMBER(REGEXP_SUBSTR(a.raw_early_out, '^[0-9]+')) * 60
                           + TO_NUMBER(REGEXP_SUBSTR(a.raw_early_out, '[0-9]+$'))
                        ELSE 0
                      END
                 ELSE 0
               END AS early_mins,
               CASE
                 WHEN a.in_time IS NOT NULL AND a.out_time IS NOT NULL AND a.out_time >= a.in_time
                 THEN ROUND((CAST(a.out_time AS DATE) - CAST(a.in_time AS DATE)) * 1440)
                 ELSE NULL
               END AS duty_mins
          FROM period_dates pd
          LEFT JOIN day_att a        ON a.att_date  = pd.cal_date
          LEFT JOIN govt_holidays gh ON gh.cal_date = pd.cal_date
          LEFT JOIN emp_weekends ew  ON ew.cal_date = pd.cal_date
         WHERE (l_emp_join_date IS NULL OR pd.cal_date >= l_emp_join_date OR a.att_date IS NOT NULL)
           AND (l_emp_sep_date  IS NULL OR pd.cal_date <= l_emp_sep_date  OR a.att_date IS NOT NULL)
      )
      SELECT c.att_date,
             TO_CHAR(c.att_date, 'DD Mon YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') AS adate,
             TO_CHAR(c.att_date, 'FmDay', 'NLS_DATE_LANGUAGE=ENGLISH') AS aday,
             c.day_cat,
             CASE WHEN c.in_time  IS NOT NULL THEN TO_CHAR(c.in_time,  'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH') END AS in_disp,
             CASE WHEN c.out_time IS NOT NULL THEN TO_CHAR(c.out_time, 'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH') END AS out_disp,
             CASE WHEN c.parsed_late_mins > 10 THEN c.parsed_late_mins ELSE 0 END AS late_mins,
             c.early_mins,
             CASE
               WHEN c.duty_mins IS NOT NULL
               THEN LPAD(TO_CHAR(TRUNC(c.duty_mins / 60)), 2, '0')
                    || ' : ' || LPAD(TO_CHAR(MOD(c.duty_mins, 60)), 2, '0')
               WHEN c.raw_duty_hours IS NOT NULL AND REGEXP_LIKE(c.raw_duty_hours, '^[0-9]+:[0-9]{1,2}$')
               THEN LPAD(REGEXP_SUBSTR(c.raw_duty_hours, '^[0-9]+'), 2, '0')
                    || ' : ' || LPAD(REGEXP_SUBSTR(c.raw_duty_hours, '[0-9]+$'), 2, '0')
               ELSE c.raw_duty_hours
             END AS duty_disp,
             c.remarks
        FROM classified c
       ORDER BY c.att_date
    ) LOOP
      -- Accumulate period-wide Attendance Summary
      IF x.day_cat = 'P' THEN
        l_tot_present := l_tot_present + 1;
      ELSIF x.day_cat = 'L' THEN
        l_tot_leave   := l_tot_leave + 1;
      ELSIF x.day_cat = 'T' THEN
        l_tot_tour    := l_tot_tour + 1;
      ELSIF x.day_cat = 'A' THEN
        l_tot_absent  := l_tot_absent + 1;
      END IF;

      IF NVL(x.early_mins, 0) > 0 THEN
        l_tot_early := l_tot_early + 1;
      END IF;

      -- Render detail row ONLY where effective Late IN > 0 (10-min grace excluded)
      IF NVL(x.late_mins, 0) > 0 THEN
        l_tot_late  := l_tot_late + 1;
        l_late_rows := l_late_rows + 1;

        sys.htp.p(
          '      <tr>' ||
          '<td class="tc nw">' || esc(x.adate) || '</td>' ||
          '<td class="tl nw">' || esc(x.aday) || '</td>' ||
          '<td class="tc">'    || esc(x.day_cat) || '</td>' ||
          '<td class="tc nw">' || esc(x.in_disp) || '</td>' ||
          '<td class="tc nw">' || esc(x.out_disp) || '</td>' ||
          '<td class="tc nw">' || fmt_int(x.late_mins) || '</td>' ||
          '<td class="tc nw">' || CASE WHEN NVL(x.early_mins, 0) > 0 THEN fmt_int(x.early_mins) ELSE '' END || '</td>' ||
          '<td class="tc nw">' || esc(x.duty_disp) || '</td>' ||
          '<td class="tl">'    || esc(x.remarks) || '</td>' ||
          '</tr>'
        );
      END IF;
    END LOOP;
  END IF;

  IF l_late_rows = 0 THEN
    sys.htp.p('      <tr><td colspan="9" class="empty-cell">No late attendance records found for the selected period (10-minute grace time excluded).</td></tr>');
  END IF;

  sys.htp.p('    </tbody>
  </table>

  <div class="att-summary">
    <div class="att-summary-title">Attendance Summary:</div>
    <div class="att-summary-grid">
      <div class="sum-col">
        <div class="sum-item"><span class="sum-lbl">Total Present:</span><span class="sum-box">' || fmt_int(l_tot_present) || '</span></div>
        <div class="sum-item"><span class="sum-lbl">Total Leave:</span><span class="sum-box">'   || fmt_int(l_tot_leave)   || '</span></div>
        <div class="sum-item"><span class="sum-lbl">Total Absent:</span><span class="sum-box">'  || fmt_int(l_tot_absent)  || '</span></div>
      </div>
      <div class="sum-col">
        <div class="sum-item"><span class="sum-lbl">Total Tour:</span><span class="sum-box">'      || fmt_int(l_tot_tour)  || '</span></div>
        <div class="sum-item"><span class="sum-lbl">Total Late IN:</span><span class="sum-box">'   || fmt_int(l_tot_late)  || '</span></div>
        <div class="sum-item"><span class="sum-lbl">Total Early Out:</span><span class="sum-box">' || fmt_int(l_tot_early) || '</span></div>
      </div>
    </div>
  </div>
</div>
</div>');
END;
