-- ============================================================================
-- Oracle APEX Page 435 - Monthly Attendance Summary Report (Location Wise)
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Parameters / Bind Variables:
--   :G_COM_ID         (required) - Active authorized Company ID (COMPANY.ID)
--   :P435_YEAR_MONTH  (required) - Year Month in YYYYMM (also accepts YYYY-MM / MON-YYYY)
--   :P435_LOCATION    (optional) - Numeric BRANCH_DEPO.ID (matches EMPLOYEES.BRANCH_ID)
--   :P435_DEPARTMENT  (optional) - Numeric DEPARTMENTS.ID (matches EMPLOYEES.DEPT_ID)
--   :PRINT_TIME       (optional) - Formatted print timestamp; falls back to SYSDATE
--
-- Data Sources (HRMS schema):
--   - COMPANY, EMPLOYEES, BRANCH_DEPO (via EMPLOYEES.BRANCH_ID), DEPARTMENTS, DESIGNATIONS
--   - ATTENDANCE_DETAILS (Present, Late IN, Early Out, Holiday/Weekend, Absent)
--   - LEAVE_REQUEST (approved, excluding EC) + unlinked LEAVE_CONSUMPTION (excluding EC)
--   - TOUR_REQ (approved full-day Tour; TOUR_STATUS IN ('A', 'APPROVED'))
--   - SHORT_LEAVE_TOUR_REQ (approved SHORT_LEAVE -> Total SLeave, SHORT_TOUR -> Total STour)
--
-- Day Classification Priority (mutually exclusive per employee/date):
--   1. Present  : ATTENDANCE_DETAILS.STATUS = 'P' (punched; takes priority even on holiday)
--   2. Holiday  : ATTENDANCE_DETAILS.STATUS IN ('W', 'G', 'H') or WEEKEND=1 / HOLIDAY=1
--   3. Tour     : STATUS IN ('T','TR','TOUR') or approved TOUR_REQ covering date
--   4. Leave    : STATUS IN ('L','LV','LEAVE') or approved LEAVE_REQUEST/LEAVE_CONSUMPTION
--   5. Absent   : Remaining scheduled working days
--   Guarantees: Present + Absent + Leave + Tour + Holiday = Total Days
-- ============================================================================
DECLARE
    l_com_id            NUMBER;
    l_loc_id            NUMBER;
    l_dept_id           NUMBER;
    l_raw_ym            VARCHAR2(30);
    l_yyyymm            VARCHAR2(6);
    l_month_start       DATE;
    l_month_end         DATE;
    l_print_time        VARCHAR2(100);

    -- Company header & logo
    l_com_found         BOOLEAN := FALSE;
    l_com_name          VARCHAR2(200);
    l_com_code          VARCHAR2(30);
    l_logo_url          VARCHAR2(500);
    c_default_logo_url  CONSTANT VARCHAR2(500) :=
        'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png';

    -- Optional filter display labels
    l_filter_loc_name   VARCHAR2(100);
    l_filter_dept_name  VARCHAR2(100);

    -- Grouping & counters
    l_curr_loc          VARCHAR2(200) := NULL;
    l_curr_dept         VARCHAR2(200) := NULL;
    l_row_count         PLS_INTEGER   := 0;

    FUNCTION esc (p_val IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN HTF.ESCAPE_SC(NVL(p_val, ''));
    END esc;

    FUNCTION fmt_int (p_val IN NUMBER) RETURN VARCHAR2 IS
    BEGIN
        RETURN TO_CHAR(NVL(p_val, 0), 'FM999999990');
    END fmt_int;

    FUNCTION parse_year_month (p_str IN VARCHAR2) RETURN VARCHAR2 IS
        l_clean VARCHAR2(30) := UPPER(TRIM(p_str));
        l_dt    DATE;
    BEGIN
        IF l_clean IS NULL THEN
            RETURN NULL;
        END IF;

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
BEGIN
    l_print_time := NVL(
        TRIM(:PRINT_TIME),
        TO_CHAR(SYSDATE, 'DD-MON-RR  HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH')
    );

    -- Parse company ID (:G_COM_ID)
    IF TRIM(:G_COM_ID) IS NOT NULL AND REGEXP_LIKE(TRIM(:G_COM_ID), '^[0-9]+$') THEN
        l_com_id := TO_NUMBER(TRIM(:G_COM_ID));
    END IF;

    -- Parse Year Month (:P435_YEAR_MONTH)
    l_raw_ym := TRIM(:P435_YEAR_MONTH);
    l_yyyymm := parse_year_month(l_raw_ym);

    -- Parse optional Location & Department IDs
    IF TRIM(:P435_LOCATION) IS NOT NULL AND REGEXP_LIKE(TRIM(:P435_LOCATION), '^[0-9]+$') THEN
        l_loc_id := TO_NUMBER(TRIM(:P435_LOCATION));
    END IF;
    IF TRIM(:P435_DEPARTMENT) IS NOT NULL AND REGEXP_LIKE(TRIM(:P435_DEPARTMENT), '^[0-9]+$') THEN
        l_dept_id := TO_NUMBER(TRIM(:P435_DEPARTMENT));
    END IF;

    -- Load Company metadata dynamically for Company-wise header & logo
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

    -- Optional filter labels for header note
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

    -- ------------------------------------------------------------------------
    -- Styles & Outer Printable Wrapper (#divToPrint)
    -- Note: CSS targets inner .p435 (never #divToPrint) so innerHTML print
    --       preserves all borders, layout, and print styling.
    -- ------------------------------------------------------------------------
    sys.htp.p('<div id="divToPrint">
<style>
.p435{max-width:1120px;margin:0 auto;padding:12px 16px 20px;background:#fff;color:#000;font-family:Arial,Helvetica,sans-serif;font-size:12px;line-height:1.3;box-sizing:border-box}
.p435 .rpt-top{display:flex;align-items:flex-start;gap:14px;margin-bottom:10px}
.p435 .rpt-logo{width:60px;height:60px;object-fit:contain;flex-shrink:0}
.p435 .rpt-brand{flex:1;min-width:0}
.p435 .rpt-company{font-size:20px;font-weight:700;font-style:italic;color:#000;margin:0;padding:0 0 6px;border-bottom:1.5px solid #444;letter-spacing:.2px}
.p435 .rpt-title{text-align:center;font-size:15px;font-weight:700;color:#000;margin:5px 0 0}
.p435 .rpt-meta{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:8px;margin:8px 0 10px;font-size:12.5px;color:#000}
.p435 .rpt-meta .meta-right{white-space:nowrap;font-size:11.5px}
.p435 .rpt-meta .meta-filter{font-size:11.5px;color:#333}
.p435 table.att-tbl{width:100%;border-collapse:collapse !important;border-spacing:0 !important;border:1.5px solid #000 !important;font-size:11.5px;table-layout:fixed}
.p435 table.att-tbl th,.p435 table.att-tbl td{border:1px solid #000 !important;padding:3px 4px;vertical-align:middle;box-sizing:border-box;word-wrap:break-word}
.p435 table.att-tbl thead th{background:#f2f2f2 !important;color:#000;font-weight:600;text-align:center;padding:4px 3px;line-height:1.25}
.p435 table.att-tbl td.tl{text-align:left;padding-left:5px}
.p435 table.att-tbl td.tc{text-align:center}
.p435 table.att-tbl td.nw{white-space:nowrap}
.p435 table.att-tbl tr.grp-loc td{background:#fff !important;text-align:left;font-weight:700;font-size:12px;padding:7px 6px 5px;border-top:1.5px solid #000 !important;border-bottom:0 !important}
.p435 table.att-tbl tr.grp-dept td{background:#fff !important;text-align:left;font-weight:700;font-size:12px;padding:4px 6px 5px;border-top:0 !important;border-bottom:1.5px solid #000 !important}
.p435 table.att-tbl tr.grp-dept.dept-sep td{border-top:1.5px solid #000 !important;padding-top:7px}
.p435 .grp-lbl{display:inline-block;min-width:92px}
.p435 .empty-state{text-align:center;padding:24px 16px;color:#555;font-size:13px;border:1px dashed #999;margin-top:12px}
.p435 .rpt-footer{margin-top:14px;padding-top:4px;border-top:1px solid #444;display:flex;justify-content:space-between;font-size:11px;color:#222}
@media print{
  @page{size:A4 landscape;margin:8mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p435{width:100%;max-width:none;margin:0;padding:0;font-size:10.5px}
  .p435 .rpt-logo{width:50px;height:50px}
  .p435 .rpt-company{font-size:17px}
  .p435 .rpt-title{font-size:13.5px}
  .p435 .rpt-meta{font-size:11px;margin:6px 0 8px}
  .p435 table.att-tbl{width:100% !important;border-collapse:collapse !important;border:1.5px solid #000 !important;font-size:10px}
  .p435 table.att-tbl th,.p435 table.att-tbl td{border:1px solid #000 !important;padding:2.5px 3px;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p435 table.att-tbl thead th{background:#f2f2f2 !important}
  .p435 table.att-tbl tr.grp-loc td{border-bottom:0 !important;font-size:10.5px}
  .p435 table.att-tbl tr.grp-dept td{border-top:0 !important;border-bottom:1.5px solid #000 !important;font-size:10.5px}
  .p435 table.att-tbl tr.grp-dept.dept-sep td{border-top:1.5px solid #000 !important}
  .p435 thead{display:table-header-group}
  .p435 tr{page-break-inside:avoid;break-inside:avoid}
}
</style>
<div class="p435">');

    -- ------------------------------------------------------------------------
    -- Validate Required Inputs (:G_COM_ID and :P435_YEAR_MONTH)
    -- ------------------------------------------------------------------------
    IF l_com_id IS NULL OR NOT l_com_found THEN
        sys.htp.p('<div class="empty-state">Valid active Company (:G_COM_ID) is required to view the Monthly Attendance Summary.</div></div></div>');
        RETURN;
    END IF;

    -- Render Company-wise Report Header
    sys.htp.p('
  <div class="rpt-top">
    <img class="rpt-logo" src="' || esc(l_logo_url) || '" alt="Company Logo" />
    <div class="rpt-brand">
      <div class="rpt-company">' || esc(l_com_name) || '</div>
      <div class="rpt-title">Monthly Attendance Summary</div>
    </div>
  </div>');

    IF l_raw_ym IS NULL THEN
        sys.htp.p('  <div class="empty-state">Please select a Year Month (e.g. YYYYMM) to generate the Monthly Attendance Summary report.</div></div></div>');
        RETURN;
    END IF;

    IF l_yyyymm IS NULL THEN
        sys.htp.p('  <div class="empty-state">Invalid Year Month value (' || esc(l_raw_ym) || '). Please select a valid month in YYYYMM format (e.g. 202611).</div></div></div>');
        RETURN;
    END IF;

    IF (TRIM(:P435_LOCATION) IS NOT NULL AND l_loc_id IS NULL)
       OR (TRIM(:P435_DEPARTMENT) IS NOT NULL AND l_dept_id IS NULL) THEN
        sys.htp.p('  <div class="empty-state">Invalid Location or Department parameter.</div></div></div>');
        RETURN;
    END IF;

    l_month_start := TO_DATE(l_yyyymm || '01', 'YYYYMMDD');
    l_month_end   := LAST_DAY(l_month_start);

    -- Date Range & Print Time Meta Bar
    sys.htp.p('
  <div class="rpt-meta">
    <div>Date : ' ||
        TO_CHAR(l_month_start, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH') || ' to ' ||
        TO_CHAR(l_month_end, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH') ||
        CASE WHEN l_filter_loc_name IS NOT NULL OR l_filter_dept_name IS NOT NULL THEN
            ' &nbsp;&nbsp;<span class="meta-filter">(' ||
            CASE WHEN l_filter_loc_name IS NOT NULL THEN 'Location: ' || esc(l_filter_loc_name) ELSE '' END ||
            CASE WHEN l_filter_loc_name IS NOT NULL AND l_filter_dept_name IS NOT NULL THEN ' | ' ELSE '' END ||
            CASE WHEN l_filter_dept_name IS NOT NULL THEN 'Department: ' || esc(l_filter_dept_name) ELSE '' END ||
            ')</span>'
        ELSE '' END || '</div>
    <div class="meta-right">Print time : &nbsp;' || esc(l_print_time) || '</div>
  </div>');

    -- ------------------------------------------------------------------------
    -- Report Table Header (14 Columns matching standard layout)
    -- ------------------------------------------------------------------------
    sys.htp.p('
  <table class="att-tbl" border="1" cellspacing="0" cellpadding="3">
    <colgroup>
      <col style="width: 9.5%;" />
      <col style="width: 22%;" />
      <col style="width: 14%;" />
      <col style="width: 8.5%;" />
      <col style="width: 5%;" />
      <col style="width: 4.5%;" />
      <col style="width: 4.5%;" />
      <col style="width: 5%;" />
      <col style="width: 4.5%;" />
      <col style="width: 4%;" />
      <col style="width: 4.5%;" />
      <col style="width: 4.5%;" />
      <col style="width: 4.75%;" />
      <col style="width: 4.75%;" />
    </colgroup>
    <thead>
      <tr>
        <th>Employee<br/>Code</th>
        <th>Employee<br/>Name</th>
        <th>Designation</th>
        <th>Location</th>
        <th>Present</th>
        <th>Late<br/>IN</th>
        <th>Early<br/>Out</th>
        <th>Absent<br/>Days</th>
        <th>Leave<br/>Days</th>
        <th>Tour</th>
        <th>Holiday</th>
        <th>Total<br/>Days</th>
        <th>Total<br/>SLeave</th>
        <th>Total<br/>STour</th>
      </tr>
    </thead>
    <tbody>');

    -- ------------------------------------------------------------------------
    -- Main Location-wise & Department-wise Monthly Attendance Query
    -- ------------------------------------------------------------------------
    FOR r IN (
        WITH scoped_emps AS (
            SELECT e.id AS emp_id,
                   NVL(TRIM(e.emp_id), TO_CHAR(e.id)) AS emp_code,
                   TRIM(e.f_name || CASE WHEN TRIM(e.l_name) IS NOT NULL THEN ' ' || TRIM(e.l_name) END) AS emp_name,
                   NVL(TRIM(ds.designation), '-') AS designation_name,
                   NVL(TRIM(bd.code), NVL(TRIM(bd.name), 'Unassigned')) AS location_code,
                   CASE
                       WHEN TRIM(bd.code) IS NOT NULL AND TRIM(bd.name) IS NOT NULL
                            AND UPPER(TRIM(bd.code)) <> UPPER(TRIM(bd.name))
                       THEN TRIM(bd.code) || ' - ' || TRIM(bd.name)
                       ELSE NVL(TRIM(bd.name), NVL(TRIM(bd.code), 'Unassigned'))
                   END AS location_label,
                   NVL(TRIM(d.dept_name), 'Unassigned') AS department_name
              FROM employees e
              LEFT JOIN branch_depo bd
                ON bd.id = e.branch_id
              LEFT JOIN departments d
                ON d.id = e.dept_id
              LEFT JOIN designations ds
                ON ds.id = e.desig_id
             WHERE e.com_id = l_com_id
               AND (l_loc_id  IS NULL OR e.branch_id = l_loc_id)
               AND (l_dept_id IS NULL OR e.dept_id   = l_dept_id)
        ),
        month_att AS (
            SELECT ad.emp_id,
                   TRUNC(ad.attendance_date) AS att_date,
                   MAX(CASE WHEN UPPER(TRIM(ad.status)) = 'P' THEN 1 ELSE 0 END) AS is_present,
                   MAX(CASE WHEN UPPER(TRIM(ad.status)) IN ('W', 'G', 'H')
                                 OR NVL(ad.weekend, 0) = 1
                                 OR NVL(ad.holiday, 0) = 1
                            THEN 1 ELSE 0 END) AS is_holiday,
                   MAX(CASE WHEN UPPER(TRIM(ad.status)) IN ('T', 'TR', 'TOUR') THEN 1 ELSE 0 END) AS is_att_tour,
                   MAX(CASE WHEN UPPER(TRIM(ad.status)) IN ('L', 'LV', 'LEAVE') THEN 1 ELSE 0 END) AS is_att_leave,
                   MAX(CASE
                           WHEN UPPER(TRIM(ad.status)) = 'P'
                            AND NVL(ad.weekend, 0) = 0
                            AND NVL(ad.holiday, 0) = 0
                            AND NVL(TRIM(ad.remarks), '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
                            AND ad.late_in IS NOT NULL
                            AND TRIM(ad.late_in) <> '0'
                            AND CASE
                                    WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+(\.[0-9]+)?$')
                                    THEN TO_NUMBER(TRIM(ad.late_in))
                                    WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+:[0-9]{1,2}$')
                                    THEN TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '^[0-9]+')) * 60
                                       + TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '[0-9]+$'))
                                    ELSE 0
                                END > 0
                           THEN 1 ELSE 0
                       END) AS is_late_in,
                   MAX(CASE
                           WHEN UPPER(TRIM(ad.status)) = 'P'
                            AND NVL(ad.weekend, 0) = 0
                            AND NVL(ad.holiday, 0) = 0
                            AND NVL(TRIM(ad.remarks), '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
                            AND ad.early_out IS NOT NULL
                            AND TRIM(ad.early_out) <> '0'
                            AND CASE
                                    WHEN REGEXP_LIKE(TRIM(ad.early_out), '^[0-9]+(\.[0-9]+)?$')
                                    THEN TO_NUMBER(TRIM(ad.early_out))
                                    WHEN REGEXP_LIKE(TRIM(ad.early_out), '^[0-9]+:[0-9]{1,2}$')
                                    THEN TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.early_out), '^[0-9]+')) * 60
                                       + TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.early_out), '[0-9]+$'))
                                    ELSE 0
                                END > 0
                           THEN 1 ELSE 0
                       END) AS is_early_out
              FROM attendance_details ad
              JOIN scoped_emps se
                ON se.emp_id = ad.emp_id
             WHERE ad.attendance_date >= l_month_start
               AND ad.attendance_date <  l_month_end + 1
               AND NVL(ad.com_id, l_com_id) = l_com_id
             GROUP BY ad.emp_id, TRUNC(ad.attendance_date)
        ),
        month_leaves AS (
            SELECT lr.empid AS emp_id,
                   TRUNC(lr.l_start_date) AS start_dt,
                   TRUNC(lr.l_end_date)   AS end_dt
              FROM leave_request lr
              JOIN scoped_emps se
                ON se.emp_id = lr.empid
              LEFT JOIN leave_types lt
                ON TO_CHAR(lt.lt_id) = TRIM(lr.leave_type)
             WHERE UPPER(TRIM(lr.leave_status)) IN ('A', 'APPROVED')
               AND UPPER(TRIM(COALESCE(lt.short_code, lr.leave_type, '#'))) <> 'EC'
               AND TRUNC(lr.l_start_date) <= l_month_end
               AND TRUNC(lr.l_end_date)   >= l_month_start
            UNION ALL
            SELECT lc.empid AS emp_id,
                   TRUNC(NVL(lc.start_date, lc.consumption_date)) AS start_dt,
                   TRUNC(NVL(lc.end_date, NVL(lc.start_date, lc.consumption_date))) AS end_dt
              FROM leave_consumption lc
              JOIN scoped_emps se
                ON se.emp_id = lc.empid
              JOIN leave_types lt
                ON lt.lt_id = lc.leave_type_id
             WHERE lc.leave_id IS NULL
               AND UPPER(TRIM(lt.short_code)) <> 'EC'
               AND NVL(lc.com_id, l_com_id) = l_com_id
               AND TRUNC(NVL(lc.start_date, lc.consumption_date)) <= l_month_end
               AND TRUNC(NVL(lc.end_date, NVL(lc.start_date, lc.consumption_date))) >= l_month_start
        ),
        month_tours AS (
            SELECT tr.empid AS emp_id,
                   TRUNC(tr.t_start_date) AS start_dt,
                   TRUNC(tr.t_end_date)   AS end_dt
              FROM tour_req tr
              JOIN scoped_emps se
                ON se.emp_id = tr.empid
             WHERE UPPER(TRIM(tr.tour_status)) IN ('A', 'APPROVED')
               AND NVL(tr.com_id, l_com_id) = l_com_id
               AND TRUNC(tr.t_start_date) <= l_month_end
               AND TRUNC(tr.t_end_date)   >= l_month_start
        ),
        daily_classified AS (
            SELECT a.emp_id,
                   a.att_date,
                   a.is_late_in,
                   a.is_early_out,
                   CASE
                       WHEN a.is_present = 1 THEN 'P'
                       WHEN a.is_holiday = 1 THEN 'H'
                       WHEN a.is_att_tour = 1
                            OR EXISTS (
                                SELECT 1
                                  FROM month_tours mt
                                 WHERE mt.emp_id = a.emp_id
                                   AND a.att_date BETWEEN mt.start_dt AND mt.end_dt
                            ) THEN 'T'
                       WHEN a.is_att_leave = 1
                            OR EXISTS (
                                SELECT 1
                                  FROM month_leaves ml
                                 WHERE ml.emp_id = a.emp_id
                                   AND a.att_date BETWEEN ml.start_dt AND ml.end_dt
                            ) THEN 'L'
                       ELSE 'A'
                   END AS day_cat
              FROM month_att a
        ),
        emp_att_summary AS (
            SELECT dc.emp_id,
                   SUM(CASE WHEN dc.day_cat = 'P' THEN 1 ELSE 0 END) AS present_days,
                   SUM(dc.is_late_in)                                AS late_in_days,
                   SUM(dc.is_early_out)                              AS early_out_days,
                   SUM(CASE WHEN dc.day_cat = 'A' THEN 1 ELSE 0 END) AS absent_days,
                   SUM(CASE WHEN dc.day_cat = 'L' THEN 1 ELSE 0 END) AS leave_days,
                   SUM(CASE WHEN dc.day_cat = 'T' THEN 1 ELSE 0 END) AS tour_days,
                   SUM(CASE WHEN dc.day_cat = 'H' THEN 1 ELSE 0 END) AS holiday_days,
                   COUNT(*)                                          AS total_days
              FROM daily_classified dc
             GROUP BY dc.emp_id
        ),
        short_summary AS (
            SELECT sl.empid AS emp_id,
                   SUM(CASE WHEN UPPER(TRIM(sl.req_category)) = 'SHORT_LEAVE' THEN 1 ELSE 0 END) AS sleave_cnt,
                   SUM(CASE WHEN UPPER(TRIM(sl.req_category)) = 'SHORT_TOUR'  THEN 1 ELSE 0 END) AS stour_cnt
              FROM short_leave_tour_req sl
              JOIN scoped_emps se
                ON se.emp_id = sl.empid
             WHERE UPPER(TRIM(sl.status)) = 'A'
               AND NVL(sl.com_id, l_com_id) = l_com_id
               AND sl.req_date >= l_month_start
               AND sl.req_date <  l_month_end + 1
             GROUP BY sl.empid
        )
        SELECT se.location_code,
               se.location_label,
               se.department_name,
               se.emp_code,
               se.emp_name,
               se.designation_name,
               s.present_days,
               s.late_in_days,
               s.early_out_days,
               s.absent_days,
               s.leave_days,
               s.tour_days,
               s.holiday_days,
               s.total_days,
               NVL(ss.sleave_cnt, 0) AS sleave_cnt,
               NVL(ss.stour_cnt, 0)  AS stour_cnt
          FROM emp_att_summary s
          JOIN scoped_emps se
            ON se.emp_id = s.emp_id
          LEFT JOIN short_summary ss
            ON ss.emp_id = s.emp_id
         ORDER BY UPPER(se.location_label),
                  UPPER(se.department_name),
                  se.emp_code
    ) LOOP
        l_row_count := l_row_count + 1;

        -- Emit Location Group Header when Location changes
        IF l_curr_loc IS NULL OR l_curr_loc <> r.location_label THEN
            l_curr_loc  := r.location_label;
            l_curr_dept := r.department_name;
            sys.htp.p('      <tr class="grp-loc"><td colspan="14"><span class="grp-lbl">Location:</span> ' || esc(r.location_label) || '</td></tr>');
            sys.htp.p('      <tr class="grp-dept"><td colspan="14"><span class="grp-lbl">Department :</span> ' || esc(r.department_name) || '</td></tr>');
        ELSIF l_curr_dept IS NULL OR l_curr_dept <> r.department_name THEN
            l_curr_dept := r.department_name;
            sys.htp.p('      <tr class="grp-dept dept-sep"><td colspan="14"><span class="grp-lbl">Department :</span> ' || esc(r.department_name) || '</td></tr>');
        END IF;

        -- Emit Employee Summary Row
        sys.htp.p(
            '      <tr>' ||
            '<td class="tl nw">' || esc(r.emp_code) || '</td>' ||
            '<td class="tl">'    || esc(r.emp_name) || '</td>' ||
            '<td class="tl">'    || esc(r.designation_name) || '</td>' ||
            '<td class="tc">'    || esc(r.location_code) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.present_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.late_in_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.early_out_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.absent_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.leave_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.tour_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.holiday_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.total_days) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.sleave_cnt) || '</td>' ||
            '<td class="tc">'    || fmt_int(r.stour_cnt) || '</td>' ||
            '</tr>'
        );
    END LOOP;

    IF l_row_count = 0 THEN
        sys.htp.p('      <tr><td colspan="14" class="tc" style="padding:14px;color:#555;font-style:italic;">No attendance records found for the selected period and filters.</td></tr>');
    END IF;

    sys.htp.p('    </tbody>
  </table>
  <div class="rpt-footer">
    <div>Total Employees: ' || l_row_count || '</div>
    <div>Company: ' || esc(NVL(l_com_code, l_com_name)) || '</div>
  </div>
</div>
</div>');
END;
