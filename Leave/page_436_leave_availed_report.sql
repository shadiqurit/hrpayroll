-- ============================================================================
-- Oracle APEX Page 436 - Leave Availed Report (Month-Wise / Date-Range-Wise)
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Parameters / Bind Variables:
--   :G_COM_ID         (required) - Active authorized Company ID (COMPANY.ID)
--   :P436_YEAR_MONTH  (optional) - Month in YYYYMM (also accepts YYYY-MM / MON-YYYY)
--   :P436_FROM_DATE   (optional) - Start date for date-range mode (overrides month)
--   :P436_TO_DATE     (optional) - End date for date-range mode (overrides month)
--   :P436_LOCATION    (optional) - Numeric BRANCH_DEPO.ID (matches EMPLOYEES.BRANCH_ID)
--   :P436_DEPARTMENT  (optional) - Numeric DEPARTMENTS.ID (matches EMPLOYEES.DEPT_ID)
--   :P436_EMPLOYEE    (optional) - Numeric EMPLOYEES.ID (single employee filter)
--   :PRINT_TIME       (optional) - Formatted print timestamp; falls back to SYSDATE
--
-- Data Sources (HRMS schema):
--   - COMPANY, EMPLOYEES, BRANCH_DEPO (via EMPLOYEES.BRANCH_ID), DEPARTMENTS, DESIGNATIONS
--   - Approved LEAVE_REQUEST (LEAVE_STATUS = 'A') linked optionally to LEAVE_CONSUMPTION
--   - Unlinked LEAVE_CONSUMPTION (LEAVE_ID IS NULL), deduped against approved LEAVE_REQUEST
--   - Active HR_EL_LEGACY_EVENT (EVENT_KIND IN ('LEAVE', 'ENCASHMENT'))
--   - Columns: SL Days | CL Days | EL Days | Total Leave (SL+CL+EL) | EL Encash (EC)
--   - Company scope flows strictly via EMPLOYEES.COM_ID = :G_COM_ID
-- ============================================================================
DECLARE
  l_com_id           NUMBER;
  l_loc_id           NUMBER;
  l_dept_id          NUMBER;
  l_emp_id           NUMBER;
  l_raw_ym           VARCHAR2(30);
  l_yyyymm           VARCHAR2(6);
  l_raw_from         VARCHAR2(40);
  l_raw_to           VARCHAR2(40);
  l_from_date        DATE;
  l_to_date          DATE;
  l_print_time       VARCHAR2(100);

  -- Company header & logo
  l_com_found        BOOLEAN := FALSE;
  l_com_name         VARCHAR2(200);
  l_com_code         VARCHAR2(30);
  l_logo_url         VARCHAR2(500);
  c_default_logo_url CONSTANT VARCHAR2(500) :=
      'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png';

  -- Optional filter labels for empty-state display
  l_filter_loc_name  VARCHAR2(100);
  l_filter_dept_name VARCHAR2(100);

  -- Grouping & summary totals
  l_curr_loc         VARCHAR2(200) := NULL;
  l_curr_dept        VARCHAR2(200) := NULL;
  l_table_open       BOOLEAN       := FALSE;
  l_row_count        PLS_INTEGER   := 0;
  l_grand_sl         NUMBER        := 0;
  l_grand_cl         NUMBER        := 0;
  l_grand_el         NUMBER        := 0;
  l_grand_total      NUMBER        := 0;
  l_grand_ec         NUMBER        := 0;

  c_tbl_head         CONSTANT VARCHAR2(2000) :=
      '  <table class="lv-tbl" border="1" cellspacing="0" cellpadding="4">' ||
      '<colgroup>' ||
      '<col style="width:12%;"/><col style="width:27%;"/><col style="width:23%;"/>' ||
      '<col style="width:7.2%;"/><col style="width:7.2%;"/><col style="width:7.2%;"/>' ||
      '<col style="width:8.2%;"/><col style="width:8.2%;"/>' ||
      '</colgroup>' ||
      '<thead><tr>' ||
      '<th>Employee<br/>code</th><th>Employee Name</th><th>Designation</th>' ||
      '<th>SL<br/>Days</th><th>CL<br/>Days</th><th>EL<br/>Days</th>' ||
      '<th>Total<br/>Leave</th><th>EL<br/>Encash</th>' ||
      '</tr></thead><tbody>';

  FUNCTION esc (p_val IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN HTF.ESCAPE_SC(NVL(p_val, ''));
  END esc;

  FUNCTION fmt_days (p_val IN NUMBER) RETURN VARCHAR2 IS
    l_n NUMBER := ROUND(NVL(p_val, 0), 2);
  BEGIN
    IF l_n = TRUNC(l_n) THEN
      RETURN TO_CHAR(l_n, 'FM999999990');
    END IF;
    RETURN RTRIM(TO_CHAR(l_n, 'FM999999990.99'), '0');
  END fmt_days;

  FUNCTION parse_year_month (p_str IN VARCHAR2) RETURN VARCHAR2 IS
    l_clean VARCHAR2(30) := UPPER(TRIM(p_str));
    l_dt    DATE;
  BEGIN
    IF l_clean IS NULL THEN RETURN NULL; END IF;
    IF REGEXP_LIKE(l_clean, '^[0-9]{6}$') THEN
      l_dt := TO_DATE(l_clean || '01', 'YYYYMMDD');
      RETURN TO_CHAR(l_dt, 'YYYYMM');
    ELSIF REGEXP_LIKE(l_clean, '^[0-9]{4}[-/][0-9]{2}$') THEN
      l_dt := TO_DATE(REPLACE(l_clean, '/', '-') || '-01', 'YYYY-MM-DD');
      RETURN TO_CHAR(l_dt, 'YYYYMM');
    END IF;
    BEGIN
      l_dt := TO_DATE('01-' || l_clean, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH');
      RETURN TO_CHAR(l_dt, 'YYYYMM');
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
    BEGIN
      l_dt := TO_DATE('01-' || l_clean, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH');
      RETURN TO_CHAR(l_dt, 'YYYYMM');
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
    RETURN NULL;
  EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
  END parse_year_month;

  FUNCTION parse_date (p_str IN VARCHAR2) RETURN DATE IS
    l_raw VARCHAR2(40) := UPPER(TRIM(p_str));
  BEGIN
    IF l_raw IS NULL THEN RETURN NULL; END IF;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'YYYY-MM-DD')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH')); EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH')); EXCEPTION WHEN OTHERS THEN NULL; END;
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

  -- Parse required Company ID (:G_COM_ID)
  IF TRIM(:G_COM_ID) IS NOT NULL AND REGEXP_LIKE(TRIM(:G_COM_ID), '^[0-9]+$') THEN
    l_com_id := TO_NUMBER(TRIM(:G_COM_ID));
  END IF;

  -- Parse period parameters (Date Range takes priority over Year Month when provided)
  l_raw_ym   := TRIM(:P436_YEAR_MONTH);
  l_raw_from := TRIM(:P436_FROM_DATE);
  l_raw_to   := TRIM(:P436_TO_DATE);

  -- Parse optional scope filters
  IF TRIM(:P436_LOCATION) IS NOT NULL AND REGEXP_LIKE(TRIM(:P436_LOCATION), '^[0-9]+$') THEN
    l_loc_id := TO_NUMBER(TRIM(:P436_LOCATION));
  END IF;
  IF TRIM(:P436_DEPARTMENT) IS NOT NULL AND REGEXP_LIKE(TRIM(:P436_DEPARTMENT), '^[0-9]+$') THEN
    l_dept_id := TO_NUMBER(TRIM(:P436_DEPARTMENT));
  END IF;
  IF TRIM(:P436_EMPLOYEE) IS NOT NULL AND REGEXP_LIKE(TRIM(:P436_EMPLOYEE), '^[0-9]+$') THEN
    l_emp_id := TO_NUMBER(TRIM(:P436_EMPLOYEE));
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

  -- --------------------------------------------------------------------------
  -- Styles & Outer Printable Wrapper (#divToPrint)
  -- CSS targets inner .p436 (never #divToPrint) for safe innerHTML printing.
  -- --------------------------------------------------------------------------
  sys.htp.p('<div id="divToPrint">
<style>
.p436{max-width:920px;margin:0 auto;padding:12px 16px 20px;background:#fff;color:#000;font-family:Arial,Helvetica,sans-serif;font-size:12px;line-height:1.35;box-sizing:border-box}
.p436 .rpt-top{display:flex;align-items:flex-start;gap:14px;margin-bottom:10px}
.p436 .rpt-logo{width:58px;height:58px;object-fit:contain;flex-shrink:0}
.p436 .rpt-brand{flex:1;min-width:0}
.p436 .rpt-company{font-size:20px;font-weight:700;font-style:italic;color:#000;margin:0;padding:0 0 6px;border-bottom:1.5px solid #444;letter-spacing:.2px}
.p436 .rpt-title{text-align:left;font-size:15px;font-weight:700;color:#000;margin:5px 0 0}
.p436 .rpt-meta{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:8px;margin:10px 0 8px;font-size:13px;color:#000}
.p436 .rpt-meta .meta-right{white-space:nowrap;font-size:12px}
.p436 .grp-section{margin-top:14px}
.p436 .grp-section.first-grp{margin-top:2px}
.p436 .grp-hdr{margin:0 0 5px;font-size:12.5px;font-weight:700;line-height:1.45;color:#000;page-break-after:avoid;break-after:avoid}
.p436 .grp-lbl{display:inline-block;min-width:96px}
.p436 table.lv-tbl{width:100%;border-collapse:collapse !important;border-spacing:0 !important;border:1.5px solid #000 !important;font-size:12px;table-layout:fixed}
.p436 table.lv-tbl th,.p436 table.lv-tbl td{border:1px solid #000 !important;padding:4px 5px;vertical-align:middle;box-sizing:border-box;word-wrap:break-word}
.p436 table.lv-tbl thead th{background:#f5f5f5 !important;color:#000;font-weight:700;text-align:center;padding:5px 4px;line-height:1.25;font-family:"Courier New",Courier,monospace}
.p436 table.lv-tbl tbody td{font-family:"Courier New",Courier,monospace;font-size:12px}
.p436 table.lv-tbl td.tl{text-align:left;padding-left:6px}
.p436 table.lv-tbl td.tc{text-align:center}
.p436 table.lv-tbl td.nw{white-space:nowrap}
.p436 .empty-state{text-align:center;padding:24px 16px;color:#555;font-size:13px;border:1px dashed #999;margin-top:12px}
.p436 .rpt-footer{margin-top:14px;padding-top:5px;border-top:1px solid #444;display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;font-size:11.5px;color:#222}
@media print{
  @page{size:A4 portrait;margin:10mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p436{width:100%;max-width:none;margin:0;padding:0;font-size:11px}
  .p436 .rpt-logo{width:48px;height:48px}
  .p436 .rpt-company{font-size:17px}
  .p436 .rpt-title{font-size:13.5px}
  .p436 .rpt-meta{font-size:11.5px;margin:6px 0 6px}
  .p436 .grp-section{margin-top:10px}
  .p436 .grp-section.first-grp{margin-top:2px}
  .p436 .grp-hdr{font-size:11px;margin:0 0 4px;page-break-after:avoid;break-after:avoid}
  .p436 table.lv-tbl{width:100% !important;border-collapse:collapse !important;border:1.5px solid #000 !important;font-size:10.5px}
  .p436 table.lv-tbl th,.p436 table.lv-tbl td{border:1px solid #000 !important;padding:3px 4px;font-size:10.5px;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p436 table.lv-tbl thead th{background:#f5f5f5 !important}
  .p436 thead{display:table-header-group}
  .p436 tr{page-break-inside:avoid;break-inside:avoid}
}
</style>
<div class="p436">');

  -- Validate required Company ID
  IF l_com_id IS NULL OR NOT l_com_found THEN
    sys.htp.p('<div class="empty-state">Valid active Company (:G_COM_ID) is required to view the Leave Availed Report.</div></div></div>');
    RETURN;
  END IF;

  -- Render Company-wise Report Header
  sys.htp.p('
  <div class="rpt-top">
    <img class="rpt-logo" src="' || esc(l_logo_url) || '" alt="Company Logo" />
    <div class="rpt-brand">
      <div class="rpt-company">' || esc(l_com_name) || '</div>
      <div class="rpt-title">Leave Availed Report</div>
    </div>
  </div>');

  -- Resolve Period: Date Range (:P436_FROM_DATE / :P436_TO_DATE) OR Month (:P436_YEAR_MONTH)
  IF l_raw_from IS NOT NULL OR l_raw_to IS NOT NULL THEN
    l_from_date := parse_date(l_raw_from);
    l_to_date   := parse_date(l_raw_to);

    IF (l_raw_from IS NOT NULL AND l_from_date IS NULL)
       OR (l_raw_to IS NOT NULL AND l_to_date IS NULL) THEN
      sys.htp.p('  <div class="empty-state">Invalid From Date or To Date format. Please use a valid date (e.g. 01-MAY-2025 or YYYY-MM-DD).</div></div></div>');
      RETURN;
    END IF;

    IF l_from_date IS NULL THEN l_from_date := l_to_date; END IF;
    IF l_to_date   IS NULL THEN l_to_date   := l_from_date; END IF;
  ELSIF l_raw_ym IS NOT NULL THEN
    l_yyyymm := parse_year_month(l_raw_ym);
    IF l_yyyymm IS NULL THEN
      sys.htp.p('  <div class="empty-state">Invalid Year Month (' || esc(l_raw_ym) || '). Use YYYYMM (e.g. 202505) or enter From Date &amp; To Date.</div></div></div>');
      RETURN;
    END IF;
    l_from_date := TO_DATE(l_yyyymm || '01', 'YYYYMMDD');
    l_to_date   := LAST_DAY(l_from_date);
  ELSE
    sys.htp.p('  <div class="empty-state">Please select a Month or enter a Date Range (From Date &amp; To Date) to view the Leave Availed Report.</div></div></div>');
    RETURN;
  END IF;

  IF l_from_date > l_to_date THEN
    sys.htp.p('  <div class="empty-state">From Date cannot be greater than To Date.</div></div></div>');
    RETURN;
  END IF;

  IF (TRIM(:P436_LOCATION) IS NOT NULL AND l_loc_id IS NULL)
     OR (TRIM(:P436_DEPARTMENT) IS NOT NULL AND l_dept_id IS NULL)
     OR (TRIM(:P436_EMPLOYEE) IS NOT NULL AND l_emp_id IS NULL) THEN
    sys.htp.p('  <div class="empty-state">Invalid Location, Department, or Employee filter parameter.</div></div></div>');
    RETURN;
  END IF;

  -- Date Range & Print Time Meta Bar (matching standard layout)
  sys.htp.p('
  <div class="rpt-meta">
    <div>Date between &nbsp;' ||
      TO_CHAR(l_from_date, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH') || ' and &nbsp;' ||
      TO_CHAR(l_to_date, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH') || '</div>
    <div class="meta-right"><strong>Print time :</strong> &nbsp;' || esc(l_print_time) || '</div>
  </div>');

  -- --------------------------------------------------------------------------
  -- Main Leave Availed Query (SL, CL, EL, Total Leave, EL Encash)
  -- --------------------------------------------------------------------------
  FOR r IN (
    WITH scoped_emps AS (
      SELECT e.id AS emp_id,
             NVL(TRIM(e.emp_id), TO_CHAR(e.id)) AS emp_code,
             TRIM(e.f_name || CASE WHEN TRIM(e.l_name) IS NOT NULL THEN ' ' || TRIM(e.l_name) END) AS emp_name,
             NVL(TRIM(ds.designation), '-') AS designation_name,
             CASE
               WHEN TRIM(bd.code) IS NOT NULL AND TRIM(bd.name) IS NOT NULL
                    AND UPPER(TRIM(bd.code)) <> UPPER(TRIM(bd.name))
               THEN TRIM(bd.code) || ' - ' || TRIM(bd.name)
               ELSE NVL(TRIM(bd.name), NVL(TRIM(bd.code), 'Unassigned'))
             END AS location_label,
             NVL(TRIM(d.dept_name), 'Unassigned') AS department_name
        FROM employees e
        LEFT JOIN branch_depo bd ON bd.id = e.branch_id
        LEFT JOIN departments d  ON d.id  = e.dept_id
        LEFT JOIN designations ds ON ds.id = e.desig_id
       WHERE e.com_id = l_com_id
         AND (l_loc_id  IS NULL OR e.branch_id = l_loc_id)
         AND (l_dept_id IS NULL OR e.dept_id   = l_dept_id)
         AND (l_emp_id  IS NULL OR e.id        = l_emp_id)
    ),
    req_rows AS (
      SELECT lr.empid AS emp_id,
             UPPER(TRIM(COALESCE(lt_posted.short_code, lt.short_code, lr.leave_type))) AS leave_type_code,
             TRUNC(lr.l_start_date) AS start_dt,
             TRUNC(NVL(lr.l_end_date, lr.l_start_date)) AS end_dt,
             NVL(lc_link.consumed_days, NVL(lr.proposed_days, 0)) AS raw_days
        FROM leave_request lr
        JOIN scoped_emps se ON se.emp_id = lr.empid
        LEFT JOIN leave_consumption lc_link ON lc_link.leave_id = lr.leave_id
        LEFT JOIN leave_types lt_posted ON lt_posted.lt_id = lc_link.leave_type_id
        LEFT JOIN leave_types lt ON TO_CHAR(lt.lt_id) = TRIM(lr.leave_type)
       WHERE UPPER(TRIM(lr.leave_status)) IN ('A', 'APPROVED')
         AND NVL(lc_link.consumed_days, NVL(lr.proposed_days, 0)) > 0
    ),
    combined_events AS (
      -- 1. Approved LEAVE_REQUEST rows (SL, CL, EL, EC)
      SELECT r.emp_id,
             r.leave_type_code,
             r.start_dt,
             r.end_dt,
             r.raw_days
        FROM req_rows r
       WHERE r.leave_type_code IN ('SL', 'CL', 'EL', 'EC')
      UNION ALL
      -- 2. Unlinked LEAVE_CONSUMPTION rows (LEAVE_ID IS NULL), excluding rows
      --    that already match an approved LEAVE_REQUEST so legacy rows are never double-counted
      SELECT lc.empid AS emp_id,
             UPPER(TRIM(lt.short_code)) AS leave_type_code,
             TRUNC(NVL(lc.start_date, lc.consumption_date)) AS start_dt,
             TRUNC(NVL(lc.end_date, NVL(lc.start_date, lc.consumption_date))) AS end_dt,
             NVL(lc.consumed_days, 0) AS raw_days
        FROM leave_consumption lc
        JOIN scoped_emps se ON se.emp_id = lc.empid
        JOIN leave_types lt ON lt.lt_id = lc.leave_type_id
       WHERE lc.leave_id IS NULL
         AND UPPER(TRIM(lt.short_code)) IN ('SL', 'CL', 'EL', 'EC')
         AND NVL(lc.consumed_days, 0) > 0
         AND NOT EXISTS (
             SELECT 1
               FROM req_rows r
              WHERE r.emp_id = lc.empid
                AND r.leave_type_code = UPPER(TRIM(lt.short_code))
                AND r.raw_days = lc.consumed_days
                AND r.start_dt = TRUNC(NVL(lc.start_date, lc.consumption_date))
                AND (r.end_dt = TRUNC(lc.end_date)
                     OR (lc.end_date IS NULL AND r.start_dt = r.end_dt))
         )
      UNION ALL
      -- 3. Active legacy EL events (historical EL leaves & EL encashments)
      SELECT l.empid AS emp_id,
             CASE WHEN UPPER(TRIM(l.event_kind)) = 'ENCASHMENT' THEN 'EC' ELSE 'EL' END AS leave_type_code,
             TRUNC(l.event_date) AS start_dt,
             TRUNC(NVL(l.end_date, l.event_date)) AS end_dt,
             NVL(l.source_days, 0) AS raw_days
        FROM hr_el_legacy_event l
        JOIN scoped_emps se ON se.emp_id = l.empid
       WHERE l.active_flag = 'Y'
         AND UPPER(TRIM(l.event_kind)) IN ('LEAVE', 'ENCASHMENT')
         AND NVL(l.source_days, 0) > 0
    ),
    period_events AS (
      SELECT e.emp_id,
             e.leave_type_code,
             CASE
               -- EL Encashment (EC) is a lump-sum day count on its transaction date: never clamp by date span
               WHEN e.leave_type_code = 'EC' THEN e.raw_days
               -- Leave fully inside the selected period: preserve exact days (supports half-days)
               WHEN e.start_dt >= l_from_date AND e.end_dt <= l_to_date THEN e.raw_days
               -- Cross-boundary leave: count only the days overlapping [l_from_date, l_to_date]
               ELSE LEAST(e.raw_days, (LEAST(e.end_dt, l_to_date) - GREATEST(e.start_dt, l_from_date)) + 1)
             END AS period_days
        FROM combined_events e
       WHERE (e.leave_type_code = 'EC' AND e.start_dt BETWEEN l_from_date AND l_to_date)
          OR (e.leave_type_code <> 'EC' AND e.start_dt <= l_to_date AND e.end_dt >= l_from_date)
    ),
    emp_totals AS (
      SELECT pe.emp_id,
             SUM(CASE WHEN pe.leave_type_code = 'SL' THEN pe.period_days ELSE 0 END) AS sl_days,
             SUM(CASE WHEN pe.leave_type_code = 'CL' THEN pe.period_days ELSE 0 END) AS cl_days,
             SUM(CASE WHEN pe.leave_type_code = 'EL' THEN pe.period_days ELSE 0 END) AS el_days,
             SUM(CASE WHEN pe.leave_type_code IN ('SL', 'CL', 'EL') THEN pe.period_days ELSE 0 END) AS total_leave,
             SUM(CASE WHEN pe.leave_type_code = 'EC' THEN pe.period_days ELSE 0 END) AS el_encash
        FROM period_events pe
       GROUP BY pe.emp_id
      HAVING SUM(pe.period_days) > 0
    )
    SELECT se.location_label,
           se.department_name,
           se.emp_code,
           se.emp_name,
           se.designation_name,
           t.sl_days,
           t.cl_days,
           t.el_days,
           t.total_leave,
           t.el_encash
      FROM emp_totals t
      JOIN scoped_emps se ON se.emp_id = t.emp_id
     ORDER BY UPPER(se.location_label),
              UPPER(se.department_name),
              se.emp_code
  ) LOOP
    l_row_count   := l_row_count   + 1;
    l_grand_sl    := l_grand_sl    + NVL(r.sl_days, 0);
    l_grand_cl    := l_grand_cl    + NVL(r.cl_days, 0);
    l_grand_el    := l_grand_el    + NVL(r.el_days, 0);
    l_grand_total := l_grand_total + NVL(r.total_leave, 0);
    l_grand_ec    := l_grand_ec    + NVL(r.el_encash, 0);

    -- Render Location & Department header ON TOP of each group's table header
    IF l_curr_loc IS NULL OR l_curr_loc <> r.location_label
       OR l_curr_dept IS NULL OR l_curr_dept <> r.department_name THEN
      IF l_table_open THEN
        sys.htp.p('    </tbody></table></div>');
      END IF;
      sys.htp.p(
        '  <div class="grp-section' || CASE WHEN NOT l_table_open THEN ' first-grp' ELSE '' END || '">' ||
        '<div class="grp-hdr">' ||
        '<div><span class="grp-lbl">Location:</span> ' || esc(r.location_label) || '</div>' ||
        '<div><span class="grp-lbl">Department:</span> ' || esc(r.department_name) || '</div>' ||
        '</div>'
      );
      sys.htp.p(c_tbl_head);
      l_table_open := TRUE;
      l_curr_loc   := r.location_label;
      l_curr_dept  := r.department_name;
    END IF;

    -- Emit Employee Leave Availed Row
    sys.htp.p(
      '      <tr>' ||
      '<td class="tl nw">' || esc(r.emp_code) || '</td>' ||
      '<td class="tl">'    || esc(r.emp_name) || '</td>' ||
      '<td class="tl">'    || esc(r.designation_name) || '</td>' ||
      '<td class="tc">'    || fmt_days(r.sl_days) || '</td>' ||
      '<td class="tc">'    || fmt_days(r.cl_days) || '</td>' ||
      '<td class="tc">'    || fmt_days(r.el_days) || '</td>' ||
      '<td class="tc">'    || fmt_days(r.total_leave) || '</td>' ||
      '<td class="tc">'    || fmt_days(r.el_encash) || '</td>' ||
      '</tr>'
    );
  END LOOP;

  IF l_table_open THEN
    sys.htp.p('    </tbody></table></div>');
  END IF;

  IF l_row_count = 0 THEN
    IF l_filter_loc_name IS NOT NULL OR l_filter_dept_name IS NOT NULL THEN
      sys.htp.p('  <div class="grp-hdr">' ||
        CASE WHEN l_filter_loc_name IS NOT NULL
             THEN '<div><span class="grp-lbl">Location:</span> ' || esc(l_filter_loc_name) || '</div>' ELSE '' END ||
        CASE WHEN l_filter_dept_name IS NOT NULL
             THEN '<div><span class="grp-lbl">Department:</span> ' || esc(l_filter_dept_name) || '</div>' ELSE '' END ||
        '</div>');
    END IF;
    sys.htp.p('  <div class="empty-state">No leave availed records found for the selected period and filters.</div>');
  END IF;

  sys.htp.p('  <div class="rpt-footer">
    <div>Total Employees: ' || l_row_count ||
      ' &nbsp;|&nbsp; SL: ' || fmt_days(l_grand_sl) ||
      ' &nbsp;|&nbsp; CL: ' || fmt_days(l_grand_cl) ||
      ' &nbsp;|&nbsp; EL: ' || fmt_days(l_grand_el) ||
      ' &nbsp;|&nbsp; Total Leave: ' || fmt_days(l_grand_total) ||
      ' &nbsp;|&nbsp; EL Encash: ' || fmt_days(l_grand_ec) || '</div>
    <div>Company: ' || esc(NVL(l_com_code, l_com_name)) || '</div>
  </div>
</div>
</div>');
END;
