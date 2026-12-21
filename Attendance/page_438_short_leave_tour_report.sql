-- ============================================================================
-- Oracle APEX Page 438 - Short Leave / Short Tour List Report
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Parameters / Bind Variables:
--   :G_COM_ID           (required) - Active authorized Company ID (COMPANY.ID)
--   :P438_FROM_DATE     (optional) - From Date filter (DD-MON-YYYY / YYYY-MM-DD / etc.)
--   :P438_TO_DATE       (optional) - To Date filter (DD-MON-YYYY / YYYY-MM-DD / etc.)
--   :P438_LOCATION      (optional) - Numeric BRANCH_DEPO.ID (matches EMPLOYEES.BRANCH_ID)
--   :P438_DEPARTMENT    (optional) - Numeric DEPARTMENTS.ID (matches EMPLOYEES.DEPT_ID)
--   :P438_EMPLOYEE      (optional) - Numeric EMPLOYEES.ID (single employee filter)
--   :P438_REQ_CATEGORY  (optional) - ALL / blank (both), SHORT_LEAVE, or SHORT_TOUR
--   :PRINT_TIME         (optional) - Formatted print timestamp; falls back to SYSDATE
--
-- Data Sources (HRMS schema):
--   - COMPANY, EMPLOYEES, BRANCH_DEPO (EMPLOYEES.BRANCH_ID), DEPARTMENTS, DESIGNATIONS
--   - SHORT_LEAVE_TOUR_REQ (Approved rows: UPPER(TRIM(STATUS)) IN ('A', 'APPROVED'))
--   - Time Semantics: IN_TIME = Start Time, OUT_TIME = End Time,
--                     Hours = ROUND((OUT_TIME - IN_TIME) * 24, 2) (fallback DURATION_MINUTES / 60)
--   - Layout: Employee-wise header box (EmployeeCode, Employee Name, Designation, Department)
--             above 6-column detail table (Date | Day | Start time | End time | Hours | Remarks)
--   - Company isolation flows strictly via EMPLOYEES.COM_ID = :G_COM_ID
-- ============================================================================
DECLARE
  l_com_id           NUMBER;
  l_loc_id           NUMBER;
  l_dept_id          NUMBER;
  l_emp_id           NUMBER;
  l_raw_from         VARCHAR2(40);
  l_raw_to           VARCHAR2(40);
  l_from_date        DATE;
  l_to_date          DATE;
  l_raw_cat          VARCHAR2(30);
  l_req_cat          VARCHAR2(20);
  l_print_time       VARCHAR2(100);
  l_period_disp      VARCHAR2(120);
  l_report_title     VARCHAR2(100);

  -- Company header & logo
  l_com_found        BOOLEAN := FALSE;
  l_com_name         VARCHAR2(200);
  l_com_code         VARCHAR2(30);
  l_logo_url         VARCHAR2(500);
  c_default_logo_url CONSTANT VARCHAR2(500) :=
    'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png';

  -- Optional filter labels for header meta / empty-state display
  l_filter_loc_name  VARCHAR2(120);
  l_filter_dept_name VARCHAR2(120);
  l_filter_emp_name  VARCHAR2(200);

  -- Employee block grouping & summary counters
  l_curr_emp_id      NUMBER        := NULL;
  l_block_open       BOOLEAN       := FALSE;
  l_emp_count        PLS_INTEGER   := 0;
  l_row_count        PLS_INTEGER   := 0;
  l_total_mins       NUMBER        := 0;
  l_remarks_html     VARCHAR2(4000);

  c_tbl_head         CONSTANT VARCHAR2(1000) :=
    '      <table class="sl-tbl">' ||
    '<colgroup><col><col><col><col><col><col></colgroup>' ||
    '<thead><tr>' ||
    '<th>Date</th>' ||
    '<th>Day</th>' ||
    '<th>Start<br/>time</th>' ||
    '<th>End<br/>time</th>' ||
    '<th>Hours</th>' ||
    '<th>Remarks</th>' ||
    '</tr></thead><tbody>';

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

  -- Formats minutes into decimal hours matching report style: .5, 2, .38, 3.23, 1.4
  FUNCTION fmt_hours (p_mins IN NUMBER) RETURN VARCHAR2 IS
    l_hrs NUMBER;
  BEGIN
    IF p_mins IS NULL OR p_mins < 0 THEN
      RETURN '';
    END IF;
    l_hrs := ROUND(p_mins / 60, 2);
    IF l_hrs = 0 THEN
      RETURN '0';
    ELSIF l_hrs = TRUNC(l_hrs) THEN
      RETURN TO_CHAR(l_hrs, 'FM999999990');
    ELSIF l_hrs < 1 THEN
      RETURN RTRIM(TO_CHAR(l_hrs, 'FM999999999.99'), '0');
    ELSE
      RETURN RTRIM(TO_CHAR(l_hrs, 'FM999999990.99'), '0');
    END IF;
  END fmt_hours;
BEGIN
  l_print_time := NVL(
    TRIM(:PRINT_TIME),
    TO_CHAR(SYSDATE, 'DD-MON-RR  HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
  );

  -- Parse required Company ID (:G_COM_ID)
  IF TRIM(:G_COM_ID) IS NOT NULL AND REGEXP_LIKE(TRIM(:G_COM_ID), '^[0-9]+$') THEN
    l_com_id := TO_NUMBER(TRIM(:G_COM_ID));
  END IF;

  -- Parse optional Date Range (:P438_FROM_DATE, :P438_TO_DATE)
  l_raw_from := TRIM(:P438_FROM_DATE);
  l_raw_to   := TRIM(:P438_TO_DATE);

  -- Parse optional Location, Department, Employee IDs
  IF TRIM(:P438_LOCATION) IS NOT NULL AND REGEXP_LIKE(TRIM(:P438_LOCATION), '^[0-9]+$') THEN
    l_loc_id := TO_NUMBER(TRIM(:P438_LOCATION));
  END IF;
  IF TRIM(:P438_DEPARTMENT) IS NOT NULL AND REGEXP_LIKE(TRIM(:P438_DEPARTMENT), '^[0-9]+$') THEN
    l_dept_id := TO_NUMBER(TRIM(:P438_DEPARTMENT));
  END IF;
  IF TRIM(:P438_EMPLOYEE) IS NOT NULL AND REGEXP_LIKE(TRIM(:P438_EMPLOYEE), '^[0-9]+$') THEN
    l_emp_id := TO_NUMBER(TRIM(:P438_EMPLOYEE));
  END IF;

  -- Parse optional Request Category (:P438_REQ_CATEGORY)
  l_raw_cat := UPPER(TRIM(:P438_REQ_CATEGORY));
  IF l_raw_cat IS NULL OR l_raw_cat = 'ALL' THEN
    l_req_cat      := NULL;
    l_report_title := 'Short Leave / Short Tour List';
  ELSIF l_raw_cat IN ('SHORT_LEAVE', 'SL') THEN
    l_req_cat      := 'SHORT_LEAVE';
    l_report_title := 'Short Leave List';
  ELSIF l_raw_cat IN ('SHORT_TOUR', 'ST') THEN
    l_req_cat      := 'SHORT_TOUR';
    l_report_title := 'Short Tour List';
  ELSE
    l_req_cat      := 'INVALID';
    l_report_title := 'Short Leave / Short Tour List';
  END IF;

  -- Load Company metadata dynamically
  IF l_com_id IS NOT NULL THEN
    BEGIN
      SELECT TRIM(name), UPPER(TRIM(code))
        INTO l_com_name, l_com_code
        FROM company
       WHERE id = l_com_id;
      l_com_found := TRUE;
    EXCEPTION WHEN NO_DATA_FOUND THEN
      l_com_found := FALSE;
    END;
  END IF;

  -- Company-wise logo resolver (customize per COM_ID if separate logo files exist)
  l_logo_url := CASE l_com_id
    WHEN 1 THEN c_default_logo_url
    WHEN 2 THEN c_default_logo_url
    WHEN 3 THEN c_default_logo_url
    ELSE c_default_logo_url
  END;

  -- Resolve optional filter labels
  IF l_loc_id IS NOT NULL THEN
    BEGIN
      SELECT CASE
               WHEN TRIM(code) IS NOT NULL AND TRIM(name) IS NOT NULL
                    AND UPPER(TRIM(code)) <> UPPER(TRIM(name))
               THEN TRIM(code) || ' - ' || TRIM(name)
               ELSE NVL(TRIM(name), TRIM(code))
             END
        INTO l_filter_loc_name
        FROM branch_depo
       WHERE id = l_loc_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_filter_loc_name := NULL;
    END;
  END IF;
  IF l_dept_id IS NOT NULL THEN
    BEGIN
      SELECT TRIM(dept_name) INTO l_filter_dept_name FROM departments WHERE id = l_dept_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_filter_dept_name := NULL;
    END;
  END IF;
  IF l_emp_id IS NOT NULL AND l_com_id IS NOT NULL THEN
    BEGIN
      SELECT NVL(TRIM(e.emp_id), TO_CHAR(e.id)) || ' - ' ||
             TRIM(e.f_name || CASE WHEN TRIM(e.l_name) IS NOT NULL THEN ' ' || TRIM(e.l_name) END)
        INTO l_filter_emp_name
        FROM employees e
       WHERE e.id     = l_emp_id
         AND e.com_id = l_com_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_filter_emp_name := NULL;
    END;
  END IF;

  -- --------------------------------------------------------------------------
  -- Styles & Outer Printable Wrapper (#divToPrint)
  -- CSS targets inner .p438 (never #divToPrint) so innerHTML printing keeps
  -- all borders, typography, and A4 portrait page-break rules intact.
  -- --------------------------------------------------------------------------
  sys.htp.p('<div id="divToPrint">
<style>
.p438{width:940px;max-width:100%;margin:0 auto;padding:10px 12px 18px;background:#fff;color:#000;font-family:Arial,Helvetica,sans-serif;box-sizing:border-box}
.p438 .report-header{display:flex;align-items:center;justify-content:center;gap:12px;padding:8px 0 10px;border-bottom:2px solid #000;margin-bottom:8px}
.p438 .logo{width:58px;height:58px;object-fit:contain;flex-shrink:0}
.p438 .title{text-align:center}
.p438 .title h1{font-size:21px;font-weight:700;margin:0 0 5px;color:#000}
.p438 .title .subtitle{font-size:15px;font-weight:700;color:#000}
.p438 .meta{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:6px 14px;margin:4px 2px 6px;font-size:12.5px;color:#000}
.p438 .meta strong{font-weight:700}
.p438 .filters-bar{display:flex;flex-wrap:wrap;gap:4px 18px;margin:0 2px 8px;font-size:12px;color:#000}
.p438 .filters-bar strong{font-weight:700}
.p438 .emp-list{border:1.5px solid #000;background:#fff}
.p438 .emp-block{border-top:1.5px solid #000}
.p438 .emp-block.first-block{border-top:0}
.p438 .emp-info{display:grid;grid-template-columns:1.06fr 0.94fr;gap:4px 16px;padding:10px 12px 12px;background:#fff;font-size:13.5px;line-height:1.45;page-break-after:avoid;break-after:avoid}
.p438 .emp-col{display:flex;flex-direction:column;gap:3px;min-width:0}
.p438 .emp-row{display:flex;align-items:baseline;gap:12px;min-width:0}
.p438 .emp-col .lbl{min-width:118px;flex-shrink:0;color:#000;font-weight:400}
.p438 .emp-col-r .lbl{min-width:96px;text-align:right;flex-shrink:0;color:#000;font-weight:400}
.p438 .emp-row .val{color:#000;word-wrap:break-word;min-width:0}
.p438 table.sl-tbl{width:100%;border-collapse:collapse !important;border-spacing:0 !important;table-layout:fixed}
.p438 table.sl-tbl colgroup col:nth-child(1){width:11.5%}
.p438 table.sl-tbl colgroup col:nth-child(2){width:10.5%}
.p438 table.sl-tbl colgroup col:nth-child(3){width:9.5%}
.p438 table.sl-tbl colgroup col:nth-child(4){width:9.5%}
.p438 table.sl-tbl colgroup col:nth-child(5){width:7%}
.p438 table.sl-tbl colgroup col:nth-child(6){width:52%}
.p438 table.sl-tbl thead th{border-top:1px solid #000 !important;border-bottom:1.5px solid #000 !important;border-left:1px solid #000 !important;border-right:1px solid #000 !important;padding:4px 4px 5px;text-align:center;vertical-align:top;font-size:13.5px;font-weight:400;line-height:1.25;background:#fff !important;color:#000}
.p438 table.sl-tbl tbody td{border-top:1px solid #000 !important;border-bottom:1px solid #000 !important;border-left:1px solid #000 !important;border-right:1px solid #000 !important;padding:3px 6px;vertical-align:middle;font-size:11.5px;line-height:1.35;word-wrap:break-word;color:#000}
.p438 table.sl-tbl th:first-child,.p438 table.sl-tbl td:first-child{border-left:0 !important}
.p438 table.sl-tbl th:last-child,.p438 table.sl-tbl td:last-child{border-right:0 !important}
.p438 table.sl-tbl tbody tr:last-child td{border-bottom:0 !important}
.p438 table.sl-tbl td.tc{text-align:center}
.p438 table.sl-tbl td.tl{text-align:left}
.p438 table.sl-tbl td.nw{white-space:nowrap}
.p438 .cat-tag{font-weight:700;font-size:10.5px}
.p438 .empty-state{text-align:center;padding:24px 16px;color:#444;font-size:13px;border:1px dashed #999;margin-top:12px}
.p438 .rpt-footer{margin-top:12px;padding-top:6px;border-top:1px solid #444;display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;font-size:12px;color:#000;page-break-before:avoid;break-before:avoid}
@media print{
  @page{size:A4 portrait;margin:10mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p438{width:100%;max-width:none;margin:0;padding:0}
  .p438 .logo{width:48px;height:48px}
  .p438 .title h1{font-size:17.5px}
  .p438 .title .subtitle{font-size:13.5px}
  .p438 .meta{font-size:11px;margin:3px 0 5px}
  .p438 .filters-bar{font-size:10.5px;margin:0 0 6px}
  .p438 .emp-list{border:1.5px solid #000 !important}
  .p438 .emp-block{border-top:1.5px solid #000 !important}
  .p438 .emp-block.first-block{border-top:0 !important}
  .p438 .emp-info{padding:8px 10px 9px;font-size:11.5px;page-break-after:avoid;break-after:avoid}
  .p438 table.sl-tbl thead{display:table-header-group}
  .p438 table.sl-tbl tr{page-break-inside:avoid;break-inside:avoid}
  .p438 table.sl-tbl thead th{font-size:11.5px;padding:3px 3px 4px;border-top:1px solid #000 !important;border-bottom:1.5px solid #000 !important;border-left:1px solid #000 !important;border-right:1px solid #000 !important}
  .p438 table.sl-tbl tbody td{font-size:10px;padding:2.5px 4px;border-top:1px solid #000 !important;border-bottom:1px solid #000 !important;border-left:1px solid #000 !important;border-right:1px solid #000 !important}
  .p438 table.sl-tbl th:first-child,.p438 table.sl-tbl td:first-child{border-left:0 !important}
  .p438 table.sl-tbl th:last-child,.p438 table.sl-tbl td:last-child{border-right:0 !important}
  .p438 table.sl-tbl tbody tr:last-child td{border-bottom:0 !important}
  .p438 .rpt-footer{font-size:10.5px}
}
</style>
<div class="p438">');

  -- Validate required Company ID
  IF l_com_id IS NULL OR NOT l_com_found THEN
    sys.htp.p('  <div class="empty-state">Valid active Company (:G_COM_ID) is required to view the Short Leave / Short Tour List.</div></div></div>');
    RETURN;
  END IF;

  -- Render Company-wise Report Header
  sys.htp.p('
  <div class="report-header">
    <img class="logo" src="' || esc(l_logo_url) || '" alt="Company Logo" />
    <div class="title">
      <h1>' || esc(l_com_name) || '</h1>
      <div class="subtitle">' || esc(l_report_title) || '</div>
    </div>
  </div>');

  -- Validate optional parameters
  l_from_date := parse_date(l_raw_from);
  l_to_date   := parse_date(l_raw_to);

  IF (l_raw_from IS NOT NULL AND l_from_date IS NULL)
     OR (l_raw_to IS NOT NULL AND l_to_date IS NULL) THEN
    sys.htp.p('  <div class="empty-state">Invalid From Date or To Date format. Please select valid dates (e.g. 01-NOV-2026).</div></div></div>');
    RETURN;
  END IF;

  IF l_from_date IS NOT NULL AND l_to_date IS NOT NULL AND l_from_date > l_to_date THEN
    sys.htp.p('  <div class="empty-state">From Date cannot be greater than To Date.</div></div></div>');
    RETURN;
  END IF;

  IF (TRIM(:P438_LOCATION) IS NOT NULL AND l_loc_id IS NULL)
     OR (TRIM(:P438_DEPARTMENT) IS NOT NULL AND l_dept_id IS NULL)
     OR (TRIM(:P438_EMPLOYEE) IS NOT NULL AND l_emp_id IS NULL)
     OR l_req_cat = 'INVALID' THEN
    sys.htp.p('  <div class="empty-state">Invalid Location, Department, Employee, or Category filter parameter.</div></div></div>');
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

  -- Date Range & Print Time Meta Bar
  sys.htp.p('
  <div class="meta">
    <div><strong>Date</strong> : &nbsp;' || l_period_disp || '</div>
    <div><strong>Print time</strong> : &nbsp;' || esc(l_print_time) || '</div>
  </div>');

  -- Active Filter Summary Bar (rendered only when at least one scope filter is active)
  IF l_filter_loc_name IS NOT NULL
     OR l_filter_dept_name IS NOT NULL
     OR l_filter_emp_name IS NOT NULL
     OR l_req_cat IS NOT NULL THEN
    sys.htp.p('  <div class="filters-bar">' ||
      CASE WHEN l_filter_loc_name IS NOT NULL
           THEN '<div><strong>Location:</strong> ' || esc(l_filter_loc_name) || '</div>' ELSE '' END ||
      CASE WHEN l_filter_dept_name IS NOT NULL
           THEN '<div><strong>Department:</strong> ' || esc(l_filter_dept_name) || '</div>' ELSE '' END ||
      CASE WHEN l_filter_emp_name IS NOT NULL
           THEN '<div><strong>Employee:</strong> ' || esc(l_filter_emp_name) || '</div>' ELSE '' END ||
      CASE WHEN l_req_cat = 'SHORT_LEAVE'
           THEN '<div><strong>Type:</strong> Short Leave</div>'
           WHEN l_req_cat = 'SHORT_TOUR'
           THEN '<div><strong>Type:</strong> Short Tour</div>' ELSE '' END ||
      '</div>');
  END IF;

  -- --------------------------------------------------------------------------
  -- Main Approved Short Leave / Short Tour Query
  -- --------------------------------------------------------------------------
  FOR r IN (
    WITH scoped_emps AS (
      SELECT e.id AS emp_id,
             NVL(TRIM(e.emp_id), TO_CHAR(e.id)) AS emp_code,
             TRIM(e.f_name || CASE WHEN TRIM(e.l_name) IS NOT NULL THEN ' ' || TRIM(e.l_name) END) AS emp_name,
             NVL(TRIM(ds.designation), '-') AS designation_name,
             NVL(TRIM(d.dept_name), '-') AS department_name,
             CASE
               WHEN TRIM(bd.code) IS NOT NULL AND TRIM(bd.name) IS NOT NULL
                    AND UPPER(TRIM(bd.code)) <> UPPER(TRIM(bd.name))
               THEN TRIM(bd.code) || ' - ' || TRIM(bd.name)
               ELSE NVL(TRIM(bd.name), NVL(TRIM(bd.code), 'Unassigned'))
             END AS location_label
        FROM employees e
        LEFT JOIN branch_depo bd  ON bd.id = e.branch_id
        LEFT JOIN departments d   ON d.id  = e.dept_id
        LEFT JOIN designations ds ON ds.id = e.desig_id
       WHERE e.com_id = l_com_id
         AND (l_loc_id  IS NULL OR e.branch_id = l_loc_id)
         AND (l_dept_id IS NULL OR e.dept_id   = l_dept_id)
         AND (l_emp_id  IS NULL OR e.id        = l_emp_id)
    ),
    sl_rows AS (
      SELECT sl.id AS req_id,
             sl.empid AS emp_id,
             UPPER(TRIM(sl.req_category)) AS req_category,
             TRUNC(sl.req_date) AS req_date,
             sl.in_time,
             sl.out_time,
             CASE
               WHEN sl.in_time IS NOT NULL
                AND sl.out_time IS NOT NULL
                AND sl.out_time >= sl.in_time
                AND (sl.out_time - sl.in_time) <= 1
               THEN ROUND((sl.out_time - sl.in_time) * 1440)
               WHEN sl.duration_minutes IS NOT NULL AND sl.duration_minutes >= 0
               THEN ROUND(sl.duration_minutes)
               ELSE NULL
             END AS duration_mins,
             CASE
               WHEN UPPER(TRIM(sl.req_category)) = 'SHORT_TOUR'
                AND TRIM(sl.destination_place) IS NOT NULL
               THEN CASE
                      WHEN TRIM(sl.reason_purpose) IS NOT NULL
                       AND INSTR(UPPER(TRIM(sl.reason_purpose)), UPPER(TRIM(sl.destination_place))) = 0
                      THEN TRIM(sl.reason_purpose) || ' (' || TRIM(sl.destination_place) || ')'
                      ELSE NVL(TRIM(sl.reason_purpose), TRIM(sl.destination_place))
                    END
               ELSE NVL(TRIM(sl.reason_purpose), TRIM(sl.comments))
             END AS remarks_text
        FROM short_leave_tour_req sl
        JOIN scoped_emps se ON se.emp_id = sl.empid
       WHERE UPPER(TRIM(sl.status)) IN ('A', 'APPROVED')
         AND (sl.com_id IS NULL OR sl.com_id = l_com_id)
         AND sl.req_date IS NOT NULL
         AND (l_req_cat   IS NULL OR UPPER(TRIM(sl.req_category)) = l_req_cat)
         AND (l_from_date IS NULL OR TRUNC(sl.req_date) >= l_from_date)
         AND (l_to_date   IS NULL OR TRUNC(sl.req_date) <= l_to_date)
    )
    SELECT se.emp_id,
           se.emp_code,
           se.emp_name,
           se.designation_name,
           se.department_name,
           se.location_label,
           sr.req_id,
           sr.req_category,
           sr.req_date,
           TO_CHAR(sr.req_date, 'DD Mon YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') AS adate,
           TO_CHAR(sr.req_date, 'FmDay', 'NLS_DATE_LANGUAGE=ENGLISH') AS aday,
           CASE
             WHEN sr.in_time IS NOT NULL
             THEN TO_CHAR(sr.in_time, 'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
           END AS starttime,
           CASE
             WHEN sr.out_time IS NOT NULL
             THEN TO_CHAR(sr.out_time, 'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
           END AS endtime,
           sr.duration_mins,
           sr.remarks_text
      FROM sl_rows sr
      JOIN scoped_emps se ON se.emp_id = sr.emp_id
     ORDER BY UPPER(se.location_label),
              UPPER(se.department_name),
              se.emp_code,
              sr.req_date,
              sr.in_time,
              sr.req_id
  ) LOOP
    l_row_count := l_row_count + 1;
    IF r.duration_mins IS NOT NULL AND r.duration_mins > 0 THEN
      l_total_mins := l_total_mins + r.duration_mins;
    END IF;

    -- Start a new Employee block whenever EMP_ID changes
    IF l_curr_emp_id IS NULL OR l_curr_emp_id <> r.emp_id THEN
      IF l_block_open THEN
        sys.htp.p('      </tbody></table>');
        sys.htp.p('    </div>');
      ELSE
        sys.htp.p('  <div class="emp-list">');
      END IF;

      l_emp_count   := l_emp_count + 1;
      l_curr_emp_id := r.emp_id;

      sys.htp.p(
        '    <div class="emp-block' || CASE WHEN NOT l_block_open THEN ' first-block' ELSE '' END || '">' ||
        '      <div class="emp-info">' ||
        '        <div class="emp-col">' ||
        '          <div class="emp-row"><span class="lbl">EmployeeCode:</span><span class="val">' || esc(r.emp_code) || '</span></div>' ||
        '          <div class="emp-row"><span class="lbl">Employee Name:</span><span class="val">' || esc(r.emp_name) || '</span></div>' ||
        '        </div>' ||
        '        <div class="emp-col emp-col-r">' ||
        '          <div class="emp-row"><span class="lbl">Designation:</span><span class="val">' || esc(r.designation_name) || '</span></div>' ||
        '          <div class="emp-row"><span class="lbl">Department:</span><span class="val">' || esc(r.department_name) || '</span></div>' ||
        '        </div>' ||
        '      </div>'
      );
      sys.htp.p(c_tbl_head);
      l_block_open := TRUE;
    END IF;

    -- Tag Short Tour rows subtly when viewing combined Short Leave / Short Tour list
    IF l_req_cat IS NULL AND r.req_category = 'SHORT_TOUR' THEN
      l_remarks_html := '<span class="cat-tag">[Short Tour]</span> ' || esc(r.remarks_text);
    ELSE
      l_remarks_html := esc(r.remarks_text);
    END IF;

    sys.htp.p(
      '        <tr>' ||
      '<td class="tc nw">' || esc(r.adate) || '</td>' ||
      '<td class="tl nw">' || esc(r.aday) || '</td>' ||
      '<td class="tc nw">' || esc(r.starttime) || '</td>' ||
      '<td class="tc nw">' || esc(r.endtime) || '</td>' ||
      '<td class="tc nw">' || esc(fmt_hours(r.duration_mins)) || '</td>' ||
      '<td class="tc">'    || l_remarks_html || '</td>' ||
      '</tr>'
    );
  END LOOP;

  IF l_block_open THEN
    sys.htp.p('      </tbody></table>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
  END IF;

  IF l_row_count = 0 THEN
    sys.htp.p('  <div class="empty-state">No approved ' ||
      CASE l_req_cat
        WHEN 'SHORT_LEAVE' THEN 'short leave'
        WHEN 'SHORT_TOUR'  THEN 'short tour'
        ELSE 'short leave or short tour'
      END || ' records found for the selected period and filters.</div>');
  END IF;

  sys.htp.p('  <div class="rpt-footer">
    <div>Total Employees: ' || TO_CHAR(l_emp_count, 'FM999999990') ||
      ' &nbsp;|&nbsp; Total Records: ' || TO_CHAR(l_row_count, 'FM999999990') ||
      ' &nbsp;|&nbsp; Total Hours: ' || esc(NVL(fmt_hours(l_total_mins), '0')) || '</div>
    <div>Company: ' || esc(NVL(l_com_code, l_com_name)) || '</div>
  </div>
</div>
</div>');
END;
