-- ============================================================================
-- Oracle APEX Page 451 - Sick Leave Status for Non-Officer (Year-Wise Log)
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Parameters / Bind Variables:
--   :G_COM_ID         (required) - Active authorized Company ID (COMPANY.ID)
--   :P451_YEAR        (required) - 4-digit Leave Year (e.g. 2026, 2025, 2024;
--                                  also accepts YYYYMM / MON-YYYY and falls
--                                  back to P451_YEAR_MONTH session state)
--   :P451_DEPARTMENT  (optional) - Numeric DEPARTMENTS.ID (blank = All Depts)
--   :PRINT_TIME       (optional) - Formatted print timestamp; fallback SYSDATE
--
-- Business Rules (HRMS schema):
--   - Non-Officer scope : JOB_GRADES.GRADE_ORDER >= 15 (Grades 15-20), resolved
--                         via NVL(DESIGNATIONS.GRADE, EMPLOYEES.JOB_ID)
--   - Company scope     : EMPLOYEES.COM_ID = :G_COM_ID
--   - Every-Year Log    : Includes active Non-Officers on roll in the selected
--                         year PLUS any separated/inactive Non-Officer who has
--                         SL allocation or consumption records in that year
--   - Sick Leave (SL)   : Full-year balance for :P451_YEAR
--       * Acquired      : SUM(LEAVE_ALLOCATION.ALLOCATED_DAYS) for SL & year
--       * Taken         : SUM(LEAVE_CONSUMPTION.CONSUMED_DAYS) for SL & year
--       * Available     : Acquired - Taken
--   - Grouping          : Grouped by Department with department subtotals &
--                         report grand totals (safe for Page 1000 print modal)
-- ============================================================================
DECLARE
  l_com_id            NUMBER;
  l_dept_id           NUMBER;
  l_raw_year          VARCHAR2(30);
  l_leave_year        NUMBER;
  l_year_start        DATE;
  l_year_end          DATE;
  l_as_on_date        DATE;
  l_print_time        VARCHAR2(100);

  -- Company header & logo
  l_com_found         BOOLEAN := FALSE;
  l_com_name          VARCHAR2(200);
  l_com_code          VARCHAR2(30);
  l_logo_url          VARCHAR2(500);
  c_default_logo_url  CONSTANT VARCHAR2(500) :=
    'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png';

  -- Optional filter display label for empty-state rendering
  l_filter_dept_name  VARCHAR2(120);

  -- Grouping & summary totals
  l_curr_dept         VARCHAR2(200) := NULL;
  l_table_open        BOOLEAN       := FALSE;
  l_dept_count        PLS_INTEGER   := 0;
  l_grp_emp_cnt       PLS_INTEGER   := 0;
  l_grp_acquired      NUMBER        := 0;
  l_grp_taken         NUMBER        := 0;
  l_grp_available     NUMBER        := 0;
  l_tot_emp_cnt       PLS_INTEGER   := 0;
  l_tot_acquired      NUMBER        := 0;
  l_tot_taken         NUMBER        := 0;
  l_tot_available     NUMBER        := 0;

  c_tbl_head          CONSTANT VARCHAR2(1400) :=
    '<table class="sl-tbl" border="1" cellspacing="0" cellpadding="4">' ||
    '<colgroup>' ||
    '<col style="width:12%;"/><col style="width:10%;"/><col style="width:24%;"/>' ||
    '<col style="width:21%;"/><col style="width:11%;"/>' ||
    '<col style="width:7.33%;"/><col style="width:7.33%;"/><col style="width:7.34%;"/>' ||
    '</colgroup>' ||
    '<thead>' ||
    '<tr>' ||
    '<th rowspan="2">Empcode</th>' ||
    '<th rowspan="2">Empcode<br/>Old</th>' ||
    '<th rowspan="2">Employee Name</th>' ||
    '<th rowspan="2">Designation</th>' ||
    '<th rowspan="2">Status</th>' ||
    '<th colspan="3">Sick Leave</th>' ||
    '</tr>' ||
    '<tr>' ||
    '<th>Acquired</th>' ||
    '<th>Taken</th>' ||
    '<th>Available</th>' ||
    '</tr>' ||
    '</thead><tbody>';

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

  FUNCTION parse_year (p_str IN VARCHAR2) RETURN NUMBER IS
    l_clean VARCHAR2(30) := UPPER(TRIM(p_str));
    l_yr    NUMBER;
    l_dt    DATE;
  BEGIN
    IF l_clean IS NULL THEN
      RETURN NULL;
    END IF;
    IF REGEXP_LIKE(l_clean, '^[0-9]{4}$') THEN
      l_yr := TO_NUMBER(l_clean);
    ELSIF REGEXP_LIKE(l_clean, '^[0-9]{6}$') THEN
      l_dt := TO_DATE(l_clean || '01', 'YYYYMMDD');
      l_yr := EXTRACT(YEAR FROM l_dt);
    ELSIF REGEXP_LIKE(l_clean, '^[0-9]{4}[-/][0-9]{2}$') THEN
      l_dt := TO_DATE(REPLACE(l_clean, '/', '-') || '-01', 'YYYY-MM-DD');
      l_yr := EXTRACT(YEAR FROM l_dt);
    ELSE
      BEGIN
        l_dt := TO_DATE('01-' || l_clean, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH');
        l_yr := EXTRACT(YEAR FROM l_dt);
      EXCEPTION WHEN OTHERS THEN
        BEGIN
          l_dt := TO_DATE('01-' || l_clean, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH');
          l_yr := EXTRACT(YEAR FROM l_dt);
        EXCEPTION WHEN OTHERS THEN
          RETURN NULL;
        END;
      END;
    END IF;

    IF l_yr BETWEEN 1990 AND 2100 THEN
      RETURN l_yr;
    END IF;
    RETURN NULL;
  EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
  END parse_year;

  PROCEDURE close_current_dept IS
  BEGIN
    IF l_table_open THEN
      sys.htp.p(
        '<tr class="sub-row">' ||
        '<td class="tl" colspan="5">Department Total (' || l_grp_emp_cnt ||
        CASE WHEN l_grp_emp_cnt = 1 THEN ' Employee' ELSE ' Employees' END || ')</td>' ||
        '<td class="tr">' || fmt_days(l_grp_acquired) || '</td>' ||
        '<td class="tr">' || fmt_days(l_grp_taken)    || '</td>' ||
        '<td class="tr' || CASE WHEN l_grp_available < 0 THEN ' neg' END || '">' ||
          fmt_days(l_grp_available) || '</td>' ||
        '</tr></tbody></table></div>'
      );
      l_table_open := FALSE;
    END IF;
    l_grp_emp_cnt   := 0;
    l_grp_acquired  := 0;
    l_grp_taken     := 0;
    l_grp_available := 0;
  END close_current_dept;
BEGIN
  l_print_time := NVL(
    TRIM(:PRINT_TIME),
    TO_CHAR(SYSDATE, 'DD-MON-RR  HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
  );

  -- Parse required Company ID (:G_COM_ID)
  IF TRIM(:G_COM_ID) IS NOT NULL AND REGEXP_LIKE(TRIM(:G_COM_ID), '^[0-9]+$') THEN
    l_com_id := TO_NUMBER(TRIM(:G_COM_ID));
  END IF;

  -- Parse Leave Year (:P451_YEAR with fallback to legacy P451_YEAR_MONTH session state)
  l_raw_year := COALESCE(
    TRIM(:P451_YEAR),
    TRIM(APEX_UTIL.GET_SESSION_STATE('P451_YEAR_MONTH'))
  );

  -- Parse optional Department (:P451_DEPARTMENT)
  IF TRIM(:P451_DEPARTMENT) IS NOT NULL AND REGEXP_LIKE(TRIM(:P451_DEPARTMENT), '^[0-9]+$') THEN
    l_dept_id := TO_NUMBER(TRIM(:P451_DEPARTMENT));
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

  l_logo_url := CASE l_com_id
    WHEN 1 THEN c_default_logo_url
    WHEN 2 THEN c_default_logo_url
    WHEN 3 THEN c_default_logo_url
    ELSE c_default_logo_url
  END;

  IF l_dept_id IS NOT NULL THEN
    BEGIN
      SELECT TRIM(dept_name)
        INTO l_filter_dept_name
        FROM departments
       WHERE id = l_dept_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN
      l_filter_dept_name := NULL;
    END;
  END IF;

  -- --------------------------------------------------------------------------
  -- Styles & Outer Printable Wrapper (#divToPrint)
  -- CSS targets inner .p451 (never #divToPrint) so innerHTML printing keeps
  -- all borders and layout cleanly in both standalone and Page 1000 modal print.
  -- --------------------------------------------------------------------------
  sys.htp.p('<div id="divToPrint">
<style>
.p451{max-width:940px;margin:0 auto;padding:12px 16px 20px;background:#fff;color:#000;font-family:Arial,Helvetica,sans-serif;font-size:12px;line-height:1.35;box-sizing:border-box}
.p451 .rpt-top{display:flex;align-items:center;justify-content:center;gap:12px;padding:6px 0 10px;border-bottom:2px solid #1f1f1f;margin-bottom:8px}
.p451 .rpt-logo{width:58px;height:58px;object-fit:contain;flex-shrink:0}
.p451 .rpt-title{text-align:center}
.p451 .rpt-company{font-size:20px;font-weight:700;color:#000;margin:0 0 4px}
.p451 .rpt-subtitle{font-size:14.5px;font-weight:700;color:#111;margin:0}
.p451 .rpt-meta{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:8px;padding:4px 2px 6px;font-size:12px;color:#000}
.p451 .rpt-meta strong{font-weight:700}
.p451 .grp-section{margin-top:14px}
.p451 .grp-section.first-grp{margin-top:4px}
.p451 .grp-hdr{margin:0 0 5px;padding:4px 2px;font-size:12.5px;color:#000;page-break-after:avoid;break-after:avoid}
.p451 .grp-hdr strong{font-weight:700}
.p451 table.sl-tbl{width:100%;border-collapse:collapse !important;border-spacing:0 !important;border:1.5px solid #000 !important;font-size:12px;table-layout:fixed}
.p451 table.sl-tbl th,.p451 table.sl-tbl td{border:1px solid #000 !important;padding:5px 6px;vertical-align:middle;box-sizing:border-box;word-wrap:break-word}
.p451 table.sl-tbl thead th{background:#f2f2f2 !important;color:#000;font-weight:700;text-align:center;line-height:1.25}
.p451 table.sl-tbl td.tl{text-align:left}
.p451 table.sl-tbl td.tc{text-align:center}
.p451 table.sl-tbl td.tr{text-align:right;font-variant-numeric:tabular-nums}
.p451 table.sl-tbl td.nw{white-space:nowrap}
.p451 table.sl-tbl tr.sub-row td{background:#f9f9f9 !important;font-weight:700}
.p451 .neg{color:#b00020;font-weight:700}
.p451 .empty-state{text-align:center;padding:24px 16px;color:#555;font-size:13px;border:1px dashed #999;margin-top:12px}
.p451 .rpt-footer{margin-top:14px;padding-top:6px;border-top:1.5px solid #333;display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;font-size:11.5px;color:#111}
@media print{
  @page{size:A4 portrait;margin:10mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p451{width:100%;max-width:none;margin:0;padding:0;font-size:10.5px}
  .p451 .rpt-logo{width:48px;height:48px}
  .p451 .rpt-company{font-size:17px}
  .p451 .rpt-subtitle{font-size:13px}
  .p451 .rpt-meta{font-size:10.5px}
  .p451 .grp-section{margin-top:10px}
  .p451 .grp-section.first-grp{margin-top:2px}
  .p451 .grp-hdr{font-size:11px;margin:0 0 3px;page-break-after:avoid;break-after:avoid}
  .p451 table.sl-tbl{width:100% !important;border-collapse:collapse !important;border:1.5px solid #000 !important;font-size:10px}
  .p451 table.sl-tbl th,.p451 table.sl-tbl td{border:1px solid #000 !important;padding:3px 5px;font-size:10px;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p451 table.sl-tbl thead th{background:#ddd !important}
  .p451 table.sl-tbl tr.sub-row td{background:#f2f2f2 !important}
  .p451 thead{display:table-header-group}
  .p451 tr{page-break-inside:avoid;break-inside:avoid}
}
</style>
<div class="p451">');

  -- Validate required Company ID
  IF l_com_id IS NULL OR NOT l_com_found THEN
    sys.htp.p('  <div class="empty-state">Valid active Company (:G_COM_ID) is required to view the Sick Leave Status for Non-Officer report.</div></div></div>');
    RETURN;
  END IF;

  -- Render Company Header
  sys.htp.p('
  <div class="rpt-top">
    <img class="rpt-logo" src="' || esc(l_logo_url) || '" alt="Company Logo" />
    <div class="rpt-title">
      <div class="rpt-company">' || esc(l_com_name) || '</div>
      <div class="rpt-subtitle">Sick Leave Status for Non-Officer</div>
    </div>
  </div>');

  -- Validate Year (:P451_YEAR)
  IF l_raw_year IS NULL THEN
    sys.htp.p('  <div class="empty-state">Please select a Year to view the Sick Leave Status for Non-Officer report.</div></div></div>');
    RETURN;
  END IF;

  l_leave_year := parse_year(l_raw_year);
  IF l_leave_year IS NULL THEN
    sys.htp.p('  <div class="empty-state">Invalid Year (' || esc(l_raw_year) || '). Please select a valid 4-digit year (e.g. 2026).</div></div></div>');
    RETURN;
  END IF;

  IF TRIM(:P451_DEPARTMENT) IS NOT NULL AND l_dept_id IS NULL THEN
    sys.htp.p('  <div class="empty-state">Invalid Department filter parameter.</div></div></div>');
    RETURN;
  END IF;

  l_year_start := TO_DATE(TO_CHAR(l_leave_year, 'FM0000') || '0101', 'YYYYMMDD');
  l_year_end   := TO_DATE(TO_CHAR(l_leave_year, 'FM0000') || '1231', 'YYYYMMDD');
  l_as_on_date := CASE
                    WHEN l_leave_year = EXTRACT(YEAR FROM SYSDATE) THEN TRUNC(SYSDATE)
                    ELSE l_year_end
                  END;

  -- Meta Bar
  sys.htp.p('
  <div class="rpt-meta">
    <div><strong>Leave Year</strong> : ' || l_leave_year ||
      ' &nbsp;|&nbsp; <strong>As on Date</strong> : ' ||
      TO_CHAR(l_as_on_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || '</div>
    <div><strong>Print time</strong> : ' || esc(l_print_time) || '</div>
  </div>');

  -- --------------------------------------------------------------------------
  -- Main Query: Non-Officer Employees (JOB_GRADES.GRADE_ORDER >= 15)
  -- with Full-Year Sick Leave Allocation, Consumption, and Available Balance
  -- Preserves historical year logs even for employees who separated later.
  -- --------------------------------------------------------------------------
  FOR r IN (
    WITH sl_alloc AS (
      SELECT la.empid AS emp_id,
             SUM(NVL(la.allocated_days, 0)) AS acquired_days
        FROM leave_allocation la
        JOIN leave_types lt ON lt.lt_id = la.leave_type_id
       WHERE la.allocation_year = l_leave_year
         AND UPPER(TRIM(lt.short_code)) = 'SL'
       GROUP BY la.empid
    ),
    sl_taken AS (
      SELECT lc.empid AS emp_id,
             SUM(NVL(lc.consumed_days, 0)) AS taken_days
        FROM leave_consumption lc
        JOIN leave_types lt ON lt.lt_id = lc.leave_type_id
       WHERE NVL(lc.consum_year, EXTRACT(YEAR FROM NVL(lc.start_date, lc.consumption_date))) = l_leave_year
         AND UPPER(TRIM(lt.short_code)) = 'SL'
       GROUP BY lc.empid
    ),
    scoped_emps AS (
      SELECT e.id AS emp_id,
             NVL(TRIM(e.emp_id), TO_CHAR(e.id)) AS emp_code,
             TRIM(e.empno) AS emp_old,
             TRIM(e.f_name || CASE WHEN TRIM(e.l_name) IS NOT NULL THEN ' ' || TRIM(e.l_name) END) AS emp_name,
             NVL(TRIM(ds.designation), '-') AS designation_name,
             CASE
               WHEN NVL(e.status, 0) = 0 THEN
                 CASE
                   WHEN NVL(TRIM(et.etype), TRIM(e.emp_type)) IS NOT NULL
                   THEN NVL(TRIM(et.etype), TRIM(e.emp_type)) || ' (Inactive)'
                   ELSE 'Inactive'
                 END
               ELSE NVL(TRIM(et.etype), TRIM(e.emp_type))
             END AS emp_status_label,
             NVL(TRIM(d.dept_name), 'Unassigned') AS department_name,
             g.grade_order
        FROM employees e
        LEFT JOIN departments d   ON d.id  = e.dept_id
        LEFT JOIN designations ds ON ds.id = e.desig_id
        JOIN job_grades g         ON g.id  = NVL(ds.grade, e.job_id)
        LEFT JOIN t_emp_typ et    ON TO_CHAR(et.id) = TRIM(e.emp_type)
       WHERE e.com_id = l_com_id
         AND g.grade_order >= 15
         AND (l_dept_id IS NULL OR e.dept_id = l_dept_id)
         AND (
           (NVL(e.status, 0) = 1
            AND (e.join_date IS NULL OR TRUNC(e.join_date) <= l_year_end)
            AND (e.sep_date  IS NULL OR TRUNC(e.sep_date)  >= l_year_start))
           OR EXISTS (SELECT 1 FROM sl_alloc sa0 WHERE sa0.emp_id = e.id)
           OR EXISTS (SELECT 1 FROM sl_taken st0 WHERE st0.emp_id = e.id)
         )
    )
    SELECT se.department_name,
           se.emp_code,
           se.emp_old,
           se.emp_name,
           se.designation_name,
           se.emp_status_label,
           NVL(sa.acquired_days, 0) AS sl_acquired,
           NVL(st.taken_days, 0)    AS sl_taken,
           NVL(sa.acquired_days, 0) - NVL(st.taken_days, 0) AS sl_available
      FROM scoped_emps se
      LEFT JOIN sl_alloc sa ON sa.emp_id = se.emp_id
      LEFT JOIN sl_taken st ON st.emp_id = se.emp_id
     ORDER BY UPPER(se.department_name),
              se.emp_code
  ) LOOP
    IF l_curr_dept IS NULL OR l_curr_dept <> r.department_name THEN
      close_current_dept;
      l_dept_count := l_dept_count + 1;
      sys.htp.p(
        '  <div class="grp-section' || CASE WHEN l_dept_count = 1 THEN ' first-grp' ELSE '' END || '">' ||
        '<div class="grp-hdr"><strong>Department :</strong> ' || esc(r.department_name) || '</div>'
      );
      sys.htp.p(c_tbl_head);
      l_table_open := TRUE;
      l_curr_dept  := r.department_name;
    END IF;

    l_grp_emp_cnt   := l_grp_emp_cnt   + 1;
    l_grp_acquired  := l_grp_acquired  + NVL(r.sl_acquired, 0);
    l_grp_taken     := l_grp_taken     + NVL(r.sl_taken, 0);
    l_grp_available := l_grp_available + NVL(r.sl_available, 0);

    l_tot_emp_cnt   := l_tot_emp_cnt   + 1;
    l_tot_acquired  := l_tot_acquired  + NVL(r.sl_acquired, 0);
    l_tot_taken     := l_tot_taken     + NVL(r.sl_taken, 0);
    l_tot_available := l_tot_available + NVL(r.sl_available, 0);

    sys.htp.p(
      '<tr>' ||
      '<td class="tl nw">' || esc(r.emp_code) || '</td>' ||
      '<td class="tc nw">' || esc(r.emp_old)  || '</td>' ||
      '<td class="tl">'    || esc(r.emp_name) || '</td>' ||
      '<td class="tl">'    || esc(r.designation_name) || '</td>' ||
      '<td class="tc">'    || esc(r.emp_status_label) || '</td>' ||
      '<td class="tr">'    || fmt_days(r.sl_acquired) || '</td>' ||
      '<td class="tr">'    || fmt_days(r.sl_taken)    || '</td>' ||
      '<td class="tr' || CASE WHEN r.sl_available < 0 THEN ' neg' END || '">' ||
        fmt_days(r.sl_available) || '</td>' ||
      '</tr>'
    );
  END LOOP;

  close_current_dept;

  IF l_tot_emp_cnt = 0 THEN
    IF l_filter_dept_name IS NOT NULL THEN
      sys.htp.p('  <div class="grp-hdr"><strong>Department :</strong> ' || esc(l_filter_dept_name) || '</div>');
    END IF;
    sys.htp.p('  <div class="empty-state">No non-officer Sick Leave records found for year ' || l_leave_year || ' and the selected department.</div>');
  END IF;

  sys.htp.p('  <div class="rpt-footer">
    <div><strong>Summary (' || l_leave_year || '):</strong> Departments: ' || l_dept_count ||
      ' &nbsp;|&nbsp; Non-Officer Employees: ' || l_tot_emp_cnt ||
      ' &nbsp;|&nbsp; Acquired: ' || fmt_days(l_tot_acquired) ||
      ' &nbsp;|&nbsp; Taken: ' || fmt_days(l_tot_taken) ||
      ' &nbsp;|&nbsp; Available: ' || fmt_days(l_tot_available) || '</div>
    <div>Company: ' || esc(NVL(l_com_code, l_com_name)) || '</div>
  </div>
</div>
</div>');
END;
