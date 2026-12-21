-- ============================================================================
-- Oracle APEX Page 446 - Employee Wise Manual Attendance Report
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Parameters / Bind Variables (Page 446 existing items):
--   :P446_EMLOYEE    (required) - Numeric EMPLOYEES.ID (matches V_EMP.EMP_ID)
--   :P446_FDATE      (optional) - From Date filter (DD-MON-YYYY / YYYY-MM-DD / etc.)
--   :P446_TDATE      (optional) - To Date filter (DD-MON-YYYY / YYYY-MM-DD / etc.)
--   :G_COM_ID        (optional) - Active Company ID; falls back to EMPLOYEES.COM_ID
--   :PRINT_TIME      (optional) - Formatted print timestamp; falls back to SYSDATE
--
-- Data Sources (HRMS schema):
--   - COMPANY, V_EMP, EMPLOYEES, DEPARTMENTS, DESIGNATIONS
--   - MANUAL_ATT (Approved rows; effective date: TRUNC(NVL(ATT_DATE, NVL(M_INTIME, M_OUTTIME))))
--   - Columns: Date | Day | Start time | End time | Hours | Remarks
--   - Footer : Total number of days (Manual Attendance): N
-- ============================================================================
DECLARE
  l_emp_id           NUMBER;
  l_g_com_id         NUMBER;
  l_com_id           NUMBER;
  l_raw_from         VARCHAR2(40);
  l_raw_to           VARCHAR2(40);
  l_from_date        DATE;
  l_to_date          DATE;
  l_print_time       VARCHAR2(100);
  l_period_disp      VARCHAR2(120);

  -- Company header & logo
  l_com_name         VARCHAR2(200);
  l_logo_url         VARCHAR2(500);
  c_default_logo_url CONSTANT VARCHAR2(500) :=
    'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png';

  -- Employee header fields
  l_emp_found        BOOLEAN := FALSE;
  l_emp_com_id       NUMBER;
  l_ipi              VARCHAR2(100);
  l_fullname         VARCHAR2(200);
  l_designation      VARCHAR2(200);
  l_department       VARCHAR2(200);

  -- Detail counters
  l_row_count        PLS_INTEGER := 0;
  l_total_days       PLS_INTEGER := 0;
  l_prev_att_date    DATE        := NULL;

  FUNCTION esc (p_val IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN HTF.ESCAPE_SC(NVL(p_val, ''));
  END esc;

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

  -- Parse required Employee ID (:P446_EMLOYEE)
  IF TRIM(:P446_EMLOYEE) IS NOT NULL AND REGEXP_LIKE(TRIM(:P446_EMLOYEE), '^[0-9]+$') THEN
    l_emp_id := TO_NUMBER(TRIM(:P446_EMLOYEE));
  END IF;

  -- Parse optional Date Range (:P446_FDATE, :P446_TDATE)
  l_raw_from := TRIM(:P446_FDATE);
  l_raw_to   := TRIM(:P446_TDATE);

  -- Resolve Company header early so the logo header always renders cleanly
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
      l_emp_found   := TRUE;
      l_emp_com_id  := e.com_id;
      l_ipi         := e.ipi;
      l_fullname    := e.fullname;
      l_department  := e.department;
      l_designation := e.designation;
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
  -- Preserves Page 446 header/logo layout; CSS targets .p446 so it never
  -- leaks into APEX UI and preserves all borders/styles on innerHTML print.
  -- --------------------------------------------------------------------------
  sys.htp.p('<div id="divToPrint">
<style>
.p446{--border:#1f1f1f;--muted:#444;--accent:#0b4a9e;--bg:#ffffff;--title:#000;width:940px;max-width:100%;margin:0 auto;background:var(--bg);color:var(--title);font-family:Arial,Helvetica,sans-serif;box-sizing:border-box}
.p446 .report-header{display:flex;align-items:center;justify-content:center;gap:10px;padding:10px 0;border-bottom:2px solid var(--border);margin-bottom:10px}
.p446 .logo{width:64px;height:64px;object-fit:contain;flex-shrink:0}
.p446 .title{text-align:center}
.p446 .title h1{font-size:22px;font-weight:700;margin:2px 0 8px;color:var(--title)}
.p446 .title .subtitle{font-size:15px;font-weight:600;color:var(--title)}
.p446 .pad{padding:8px 18px 12px}
.p446 .meta{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:8px;margin-top:2px;font-size:12px}
.p446 .meta strong,.p446 .label{font-weight:700}
.p446 .ftdt,.p446 .info,.p446 tbody td{font-size:13px}
.p446 .info{display:grid;grid-template-columns:1fr 1fr;gap:6px 18px;padding:12px 14px;border:1px solid var(--border);border-bottom:none;background:#fff}
.p446 .info div{display:flex;gap:6px}
.p446 .label{min-width:130px;color:#000;flex-shrink:0}
.p446 table{width:100%;border-collapse:collapse !important;border-spacing:0 !important;table-layout:fixed}
.p446 thead th{border:1px solid #000 !important;padding:6px 4px;text-align:center;vertical-align:middle;font-size:13px;font-weight:700;background:#f5f5f5 !important;color:#000}
.p446 tbody td{border:1px solid var(--border) !important;padding:5px 6px;vertical-align:middle;word-wrap:break-word;color:#000}
.p446 tbody td.tc{text-align:center}
.p446 tbody td.tl{text-align:left}
.p446 tbody td.nw{white-space:nowrap}
.p446 tbody td.empty-cell{text-align:center;padding:14px 8px;color:var(--muted);font-style:italic}
.p446 colgroup col:first-child{width:14%}
.p446 colgroup col:nth-child(2){width:13%}
.p446 colgroup col:nth-child(3),.p446 colgroup col:nth-child(4){width:13%}
.p446 colgroup col:nth-child(5){width:10%}
.p446 colgroup col:nth-child(6){width:37%}
.p446 .footer{margin-top:12px;padding:10px 50px;font-size:13px;font-weight:600;color:#000;page-break-before:avoid;break-before:avoid}
.p446 .empty-state{text-align:center;padding:24px 16px;color:var(--muted);font-size:13px;border:1px dashed #999;margin-top:12px}
@media print{
  @page{size:A4 portrait;margin:10mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p446{width:100%;max-width:none;margin:0;padding:0;border:0;box-shadow:none}
  .p446 .logo{width:54px;height:54px;border-color:#000}
  .p446 .title h1{font-size:18px}
  .p446 .title .subtitle{font-size:13.5px}
  .p446 .pad{padding:6px 6px 8px}
  .p446 .info{padding:8px 10px;font-size:11.5px;border:1px solid #000 !important;border-bottom:none !important;page-break-after:avoid;break-after:avoid}
  .p446 thead{display:table-header-group}
  .p446 tr{page-break-inside:avoid;break-inside:avoid}
  .p446 thead th{background:#ddd !important;font-size:11px;padding:4px 3px;border:1px solid #000 !important;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p446 tbody td{font-size:11px;padding:3.5px 5px;border:1px solid #000 !important}
  .p446 .footer{padding:8px 36px;font-size:12px}
}
</style>
<div class="page p446">
  <div class="report-header">
    <img class="logo" src="' || esc(l_logo_url) || '" alt="IBN SINA Logo" />
    <div class="title">' ||
      CASE WHEN l_com_name IS NOT NULL THEN '<h1 class="ull">' || esc(l_com_name) || '</h1>' ELSE '' END || '
      <div class="subtitle">Employee Wise Manual Attendance</div>
    </div>
  </div>');

  -- Validate required Employee selection (:P446_EMLOYEE)
  IF l_emp_id IS NULL THEN
    sys.htp.p('  <div class="empty-state">Please select an Employee to view the Manual Attendance Report.</div></div></div>');
    RETURN;
  END IF;

  -- Validate optional Date Range (:P446_FDATE, :P446_TDATE)
  l_from_date := parse_date(l_raw_from);
  l_to_date   := parse_date(l_raw_to);

  IF (l_raw_from IS NOT NULL AND l_from_date IS NULL)
     OR (l_raw_to IS NOT NULL AND l_to_date IS NULL) THEN
    sys.htp.p('  <div class="empty-state">Invalid From Date or To Date format. Please select valid dates.</div></div></div>');
    RETURN;
  END IF;

  IF l_from_date IS NOT NULL AND l_to_date IS NOT NULL AND l_from_date > l_to_date THEN
    sys.htp.p('  <div class="empty-state">From Date cannot be greater than To Date.</div></div></div>');
    RETURN;
  END IF;

  IF NOT l_emp_found THEN
    sys.htp.p('  <div class="empty-state">No employee record found for the selected Employee.</div></div></div>');
    RETURN;
  END IF;

  l_period_disp := CASE
    WHEN l_from_date IS NOT NULL AND l_to_date IS NOT NULL THEN
      TO_CHAR(l_from_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || ' &nbsp;to&nbsp; ' ||
      TO_CHAR(l_to_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')
    WHEN l_from_date IS NOT NULL THEN
      'From ' || TO_CHAR(l_from_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')
    WHEN l_to_date IS NOT NULL THEN
      'Up to ' || TO_CHAR(l_to_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')
    ELSE
      'All Dates'
  END;

  -- Date Range & Print Time Meta Header
  sys.htp.p('
  <div class="header pad">
    <div class="meta">
      <div class="ftdt"><strong>Date</strong> : &nbsp;' || l_period_disp || '</div>
      <div><strong>Print time</strong> : &nbsp;' || esc(l_print_time) || '</div>
    </div>
  </div>

  <!-- Employee details -->
  <div class="info">
    <div><span class="label">EmployeeCode:</span> <span>' || esc(l_ipi) || '</span></div>
    <div><span class="label">Designation:</span> <span>' || esc(l_designation) || '</span></div>
    <div><span class="label">Employee Name:</span> <span>' || esc(l_fullname) || '</span></div>
    <div><span class="label">Department:</span> <span>' || esc(l_department) || '</span></div>
  </div>

  <div class="table-wrap">
    <table>
      <colgroup><col><col><col><col><col><col></colgroup>
      <thead>
        <tr>
          <th>Date</th>
          <th>Day</th>
          <th>Start<br/>time</th>
          <th>End<br/>time</th>
          <th>Hours</th>
          <th>Remarks</th>
        </tr>
      </thead>
      <tbody>');

  -- --------------------------------------------------------------------------
  -- Approved Manual Attendance Rows for Selected Employee
  -- --------------------------------------------------------------------------
  FOR x IN (
    WITH manual_rows AS (
      SELECT ma.id AS ma_id,
             TRUNC(NVL(ma.att_date, NVL(ma.m_intime, ma.m_outtime))) AS eff_att_date,
             ma.m_intime,
             ma.m_outtime,
             CASE
               WHEN ma.m_intime IS NOT NULL
                AND ma.m_outtime IS NOT NULL
                AND ma.m_outtime >= ma.m_intime
                AND (ma.m_outtime - ma.m_intime) <= 1
               THEN ROUND((ma.m_outtime - ma.m_intime) * 1440)
               ELSE NULL
             END AS duration_mins,
             NVL(TRIM(ma.reason), TRIM(ma.comments)) AS rema
        FROM manual_att ma
       WHERE ma.empid = l_emp_id
         AND (l_com_id IS NULL OR ma.com_id IS NULL OR ma.com_id = l_com_id)
         AND NVL(ma.att_date, NVL(ma.m_intime, ma.m_outtime)) IS NOT NULL
         AND UPPER(TRIM(ma.status)) IN ('A', 'APPROVED')
    )
    SELECT mr.ma_id,
           mr.eff_att_date,
           TO_CHAR(mr.eff_att_date, 'DD Mon YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') AS adate,
           TO_CHAR(mr.eff_att_date, 'FmDay', 'NLS_DATE_LANGUAGE=ENGLISH') AS aday,
           CASE
             WHEN mr.m_intime IS NOT NULL
             THEN TO_CHAR(mr.m_intime, 'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
           END AS starttime,
           CASE
             WHEN mr.m_outtime IS NOT NULL
             THEN TO_CHAR(mr.m_outtime, 'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
           END AS endtime,
           CASE
             WHEN mr.duration_mins IS NOT NULL
             THEN LPAD(TO_CHAR(TRUNC(mr.duration_mins / 60)), 2, '0')
                  || ':' || LPAD(TO_CHAR(MOD(mr.duration_mins, 60)), 2, '0')
           END AS hours_disp,
           mr.rema
      FROM manual_rows mr
     WHERE (l_from_date IS NULL OR mr.eff_att_date >= l_from_date)
       AND (l_to_date   IS NULL OR mr.eff_att_date <= l_to_date)
     ORDER BY mr.eff_att_date,
              mr.ma_id
  ) LOOP
    l_row_count := l_row_count + 1;

    IF l_prev_att_date IS NULL OR x.eff_att_date <> l_prev_att_date THEN
      l_total_days    := l_total_days + 1;
      l_prev_att_date := x.eff_att_date;
    END IF;

    sys.htp.p(
      '        <tr>' ||
      '<td class="tc nw">' || esc(x.adate) || '</td>' ||
      '<td class="tl nw">' || esc(x.aday) || '</td>' ||
      '<td class="tc nw">' || esc(x.starttime) || '</td>' ||
      '<td class="tc nw">' || esc(x.endtime) || '</td>' ||
      '<td class="tc nw">' || esc(x.hours_disp) || '</td>' ||
      '<td class="tc">'    || esc(x.rema) || '</td>' ||
      '</tr>'
    );
  END LOOP;

  IF l_row_count = 0 THEN
    sys.htp.p('        <tr><td colspan="6" class="empty-cell">No manual attendance records found for the selected period.</td></tr>');
  END IF;

  sys.htp.p('      </tbody>
    </table>
  </div>

  <div class="footer">Total number of days (Manual Attendance):&nbsp;&nbsp;' ||
    TO_CHAR(l_total_days, 'FM999999990') || '</div>
</div>
</div>');
END;
