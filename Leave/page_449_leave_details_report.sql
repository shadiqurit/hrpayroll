-- ============================================================================
-- Oracle APEX Page 449 - Employee Leave Details Report (PL/SQL Dynamic Content)
-- ============================================================================
-- Page Items used:
--   :P449_EMPLOYEE  (required) - Numeric EMPLOYEES.ID (matches V_EMP.EMP_ID)
--   :PRINT_TIME     (optional) - Formatted print timestamp; falls back to SYSDATE
--
-- Data Sources (HRMS schema):
--   1. Employee Header          : V_EMP + EMPLOYEES.EMPNO (Emp OLD)
--   2. Leave Summary            :
--        - Earned Leave (EL)    : Cumulative carry-forward via V_EL_YEAR_BALANCE
--                                 (earned + opening_adjustment) minus all active
--                                 HR_EL_LEGACY_EVENT (LEAVE, ENCASHMENT) and
--                                 LEAVE_CONSUMPTION (EL, EC) up to current year.
--        - Casual Leave (CL)    : Current-year V_LEAVE_YEAR_BALANCE plus
--                                 current-year Late Attendance CL deductions
--                                 (FLOOR(late_days / 3) per calendar month).
--        - Sick Leave (SL)      : Current-year V_LEAVE_YEAR_BALANCE.
--        - Other Leave Types    : Any other type (RL, ML, etc., excluding EC)
--                                 with current-year allocation or consumption.
--   3. EL Settlement            : Active HR_EL_LEGACY_EVENT (ENCASHMENT)
--                                 UNION ALL LEAVE_CONSUMPTION (EC).
--   4. Leave Details            : All-year LEAVE_CONSUMPTION (excluding EC)
--                                 UNION ALL active HR_EL_LEGACY_EVENT (LEAVE).
--   5. Leave for Late Attendance: All-time ATTENDANCE_DETAILS present working
--                                 days with late_in > 0 (every 3 lates in a
--                                 calendar month = 1 day Casual Leave).
--
-- Note: If you later start posting late-attendance deductions directly into
--       LEAVE_CONSUMPTION, remove "+ l_cur_year_late_cl" from CL Taken below
--       so late days are not deducted twice.
-- ============================================================================
DECLARE
    l_emp_id            NUMBER;
    l_report_year       CONSTANT NUMBER := EXTRACT(YEAR FROM SYSDATE);
    l_as_on_date        CONSTANT DATE   := TRUNC(SYSDATE);
    l_print_time        VARCHAR2(100);
    l_emp_found         BOOLEAN := FALSE;

    -- Employee header fields
    l_ipi               VARCHAR2(100);
    l_emp_old           VARCHAR2(100);
    l_fullname          VARCHAR2(200);
    l_department        VARCHAR2(200);
    l_designation       VARCHAR2(200);
    l_employment        VARCHAR2(100);

    -- Leave Summary totals
    l_el_acquired       NUMBER := 0;
    l_el_taken          NUMBER := 0;
    l_el_available      NUMBER := 0;

    l_cl_acquired       NUMBER := 0;
    l_cl_consumed       NUMBER := 0;
    l_cur_year_late_cl  NUMBER := 0;
    l_cl_taken          NUMBER := 0;
    l_cl_available      NUMBER := 0;

    l_sl_acquired       NUMBER := 0;
    l_sl_taken          NUMBER := 0;
    l_sl_available      NUMBER := 0;

    -- Row counters / totals for empty-state handling
    l_settle_count      PLS_INTEGER := 0;
    l_settle_total      NUMBER := 0;
    l_detail_count      PLS_INTEGER := 0;
    l_late_count        PLS_INTEGER := 0;

    FUNCTION fmt_days (p_val IN NUMBER) RETURN VARCHAR2 IS
        l_n NUMBER := ROUND(NVL(p_val, 0), 2);
    BEGIN
        IF l_n = TRUNC(l_n) THEN
            RETURN TO_CHAR(l_n, 'FM999999990');
        END IF;
        RETURN RTRIM(TO_CHAR(l_n, 'FM999999990.99'), '0');
    END fmt_days;

    FUNCTION esc (p_val IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN HTF.ESCAPE_SC(NVL(p_val, ''));
    END esc;
BEGIN
    l_print_time := NVL(TRIM(:PRINT_TIME), TO_CHAR(SYSDATE, 'DD-Mon-YYYY HH12:MI:SS AM', 'NLS_DATE_LANGUAGE=ENGLISH'));

    -- ------------------------------------------------------------------------
    -- Shared Styles & Outer Printable Wrapper (#divToPrint)
    -- ------------------------------------------------------------------------
    sys.htp.p('<div id="divToPrint">
<style>
  :root {
    --border: #1f1f1f;
    --muted: #555;
    --accent: #0b4a9e;
    --bg: #ffffff;
    --title: #000;
  }
  #divToPrint .page {
    width: 940px;
    margin: 0 auto;
    background: var(--bg);
    color: var(--title);
    font-family: Arial, Helvetica, sans-serif;
  }
  #divToPrint .report-header {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 10px;
    padding: 10px 0;
    border-bottom: 2px solid var(--border);
    margin-bottom: 8px;
  }
  #divToPrint .logo {
    width: 64px;
    height: 64px;
    object-fit: contain;
  }
  #divToPrint .title {
    text-align: center;
  }
  #divToPrint .title h1 {
    font-size: 20px;
    margin: 2px 0 6px;
    font-weight: 700;
  }
  #divToPrint .title .subtitle {
    font-size: 15px;
    font-weight: 600;
  }
  #divToPrint .pad {
    padding: 4px 5px;
  }
  #divToPrint .meta {
    display: flex;
    justify-content: space-between;
    margin-top: 2px;
    font-size: 11px;
  }
  #divToPrint .meta strong {
    font-weight: 700;
  }
  #divToPrint .info {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 6px 24px;
    font-size: 13px;
    padding: 10px 14px;
    margin-bottom: 8px;
  }
  #divToPrint .info div {
    display: flex;
    gap: 6px;
  }
  #divToPrint .label {
    min-width: 135px;
    color: #000;
    font-weight: 700;
    flex-shrink: 0;
  }
  #divToPrint .two-col {
    display: grid;
    grid-template-columns: 1.35fr 1fr;
    gap: 20px;
    align-items: start;
    margin-bottom: 14px;
  }
  #divToPrint h2 {
    font-size: 14px;
    font-weight: 700;
    margin: 6px 0 5px;
    color: #000;
  }
  #divToPrint table {
    border-collapse: collapse;
    width: 100%;
    margin-bottom: 4px;
    font-size: 12px;
  }
  #divToPrint th,
  #divToPrint td {
    border: 1px solid #000;
    padding: 5px 8px;
    text-align: center;
  }
  #divToPrint th {
    background: #f2f2f2;
    font-weight: 700;
  }
  #divToPrint td.text-left {
    text-align: left;
  }
  #divToPrint tr.total-row td {
    font-weight: 700;
    background: #f9f9f9;
  }
  #divToPrint .empty-cell {
    color: var(--muted);
    font-style: italic;
    padding: 8px;
  }
  #divToPrint .empty-state {
    text-align: center;
    padding: 28px 16px;
    color: var(--muted);
    font-size: 13px;
    border: 1px dashed #bbb;
    margin-top: 12px;
  }
  #divToPrint .neg {
    color: #b00020;
    font-weight: 700;
  }
  @media print {
    html, body { background: #fff; }
    body { padding: 0; margin: 0; }
    #divToPrint .page {
      width: auto;
      margin: 0;
      border: 0;
      box-shadow: none;
    }
    #divToPrint thead {
      display: table-header-group;
    }
    #divToPrint tr {
      page-break-inside: avoid;
      break-inside: avoid;
    }
    #divToPrint thead th {
      background: #ddd !important;
      -webkit-print-color-adjust: exact;
      print-color-adjust: exact;
    }
    #divToPrint table {
      font-size: 10px;
    }
    #divToPrint th,
    #divToPrint td {
      font-size: 10px;
      padding: 3px 6px;
    }
    #divToPrint .info {
      font-size: 11px;
      padding: 6px 8px;
    }
    #divToPrint h2 {
      font-size: 12px;
    }
  }
</style>
<div class="page">
  <div class="report-header">
    <img class="logo" src="http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png" alt="IBN SINA Logo" />
    <div class="title">
      <h1>The IBN SINA Pharmaceutical Industry PLC</h1>
      <div class="subtitle">Employee Leave Details</div>
    </div>
  </div>
  <div class="header pad">
    <div class="meta">
      <div><strong>As on date:</strong> ' || TO_CHAR(l_as_on_date, 'DD-Mon-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || '</div>
      <div><strong>Print time:</strong> ' || esc(l_print_time) || '</div>
    </div>
  </div>');

    -- ------------------------------------------------------------------------
    -- Validate :P449_EMPLOYEE
    -- ------------------------------------------------------------------------
    IF :P449_EMPLOYEE IS NULL OR NOT REGEXP_LIKE(TRIM(:P449_EMPLOYEE), '^[0-9]+$') THEN
        sys.htp.p('  <div class="empty-state">Please select an employee to view the Leave Details Report.</div>');
        sys.htp.p('</div></div>');
        RETURN;
    END IF;

    l_emp_id := TO_NUMBER(TRIM(:P449_EMPLOYEE));

    -- ------------------------------------------------------------------------
    -- 1. Employee Details (V_EMP + EMPLOYEES.EMPNO for Emp OLD)
    -- ------------------------------------------------------------------------
    FOR e IN (
        SELECT v.emp_id,
               v.ipi,
               e.empno AS emp_old,
               v.fullname,
               v.department,
               v.designation,
               v.employment
          FROM v_emp v
          LEFT JOIN employees e
            ON e.id = v.emp_id
         WHERE v.emp_id = l_emp_id
    ) LOOP
        l_emp_found   := TRUE;
        l_ipi         := e.ipi;
        l_emp_old     := e.emp_old;
        l_fullname    := e.fullname;
        l_department  := e.department;
        l_designation := e.designation;
        l_employment  := e.employment;
    END LOOP;

    IF NOT l_emp_found THEN
        sys.htp.p('  <div class="empty-state">No employee record found for the selected ID.</div>');
        sys.htp.p('</div></div>');
        RETURN;
    END IF;

    sys.htp.p('
  <div class="info">
    <div><span class="label">Emp Code:</span><span>' || esc(NVL(l_ipi, '-')) || '</span></div>
    <div><span class="label">Employment Status:</span><span>' || esc(NVL(l_employment, '-')) || '</span></div>
    <div><span class="label">Employee Name:</span><span>' || esc(NVL(l_fullname, '-')) || '</span></div>
    <div><span class="label">Emp OLD:</span><span>' || esc(NVL(l_emp_old, '-')) || '</span></div>
    <div><span class="label">Designation:</span><span>' || esc(NVL(l_designation, '-')) || '</span></div>
    <div><span class="label">Department:</span><span>' || esc(NVL(l_department, '-')) || '</span></div>
  </div>');

    -- ------------------------------------------------------------------------
    -- 2. Compute Current-Year Late Attendance CL Deductions (3 lates/month = 1 CL)
    -- ------------------------------------------------------------------------
    SELECT NVL(SUM(m.late_leave_days), 0)
      INTO l_cur_year_late_cl
      FROM (
          SELECT TRUNC(ad.attendance_date, 'MM') AS month_start,
                 FLOOR(COUNT(DISTINCT TRUNC(ad.attendance_date)) / 3) AS late_leave_days
            FROM attendance_details ad
           WHERE ad.emp_id = l_emp_id
             AND ad.attendance_date >= TRUNC(l_as_on_date, 'YYYY')
             AND ad.attendance_date < l_as_on_date + 1
             AND UPPER(TRIM(ad.status)) = 'P'
             AND NVL(ad.weekend, 0) = 0
             AND NVL(ad.holiday, 0) = 0
             AND NVL(TRIM(ad.remarks), '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
             AND CASE
                     WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+(\.[0-9]+)?$')
                     THEN TO_NUMBER(TRIM(ad.late_in))
                     WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+:[0-9]{1,2}$')
                     THEN TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '^[0-9]+')) * 60
                        + TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '[0-9]+$'))
                     ELSE 0
                 END > 0
           GROUP BY TRUNC(ad.attendance_date, 'MM')
      ) m;

    -- ------------------------------------------------------------------------
    -- 3. Compute Leave Summary Figures
    -- ------------------------------------------------------------------------
    -- 3a. Earned Leave (EL) - cumulative carry-forward across all service years
    SELECT NVL(SUM(y.earned_days + y.opening_adjustment), 0)
      INTO l_el_acquired
      FROM v_el_year_balance y
     WHERE y.empid = l_emp_id
       AND y.leave_year <= l_report_year;

    SELECT NVL(SUM(t.taken_days), 0)
      INTO l_el_taken
      FROM (
          SELECT l.source_days AS taken_days
            FROM hr_el_legacy_event l
           WHERE l.empid = l_emp_id
             AND l.active_flag = 'Y'
             AND l.event_kind IN ('LEAVE', 'ENCASHMENT')
             AND l.event_year <= l_report_year
          UNION ALL
          SELECT lc.consumed_days AS taken_days
            FROM leave_consumption lc
            JOIN leave_types lt
              ON lt.lt_id = lc.leave_type_id
           WHERE lc.empid = l_emp_id
             AND UPPER(TRIM(lt.short_code)) IN ('EL', 'EC')
             AND NVL(lc.consum_year, EXTRACT(YEAR FROM NVL(lc.start_date, lc.consumption_date))) <= l_report_year
      ) t;

    l_el_available := l_el_acquired - l_el_taken;

    -- 3b. Casual Leave (CL) & Sick Leave (SL) - current calendar year
    SELECT NVL(SUM(CASE WHEN UPPER(TRIM(lt.short_code)) = 'CL' THEN b.allocated_days ELSE 0 END), 0),
           NVL(SUM(CASE WHEN UPPER(TRIM(lt.short_code)) = 'CL' THEN b.consumed_days  ELSE 0 END), 0),
           NVL(SUM(CASE WHEN UPPER(TRIM(lt.short_code)) = 'SL' THEN b.allocated_days ELSE 0 END), 0),
           NVL(SUM(CASE WHEN UPPER(TRIM(lt.short_code)) = 'SL' THEN b.consumed_days  ELSE 0 END), 0)
      INTO l_cl_acquired,
           l_cl_consumed,
           l_sl_acquired,
           l_sl_taken
      FROM v_leave_year_balance b
      JOIN leave_types lt
        ON lt.lt_id = b.leave_type_id
     WHERE b.empid = l_emp_id
       AND b.leave_year = l_report_year
       AND UPPER(TRIM(lt.short_code)) IN ('CL', 'SL');

    l_cl_taken     := l_cl_consumed + l_cur_year_late_cl;
    l_cl_available := l_cl_acquired - l_cl_taken;
    l_sl_available := l_sl_acquired - l_sl_taken;

    -- ------------------------------------------------------------------------
    -- Top Row: Leave Summary (Left) + EL Settlement (Right)
    -- ------------------------------------------------------------------------
    sys.htp.p('
  <div class="two-col">
    <div>
      <h2>Leave Summary (' || l_report_year || ')</h2>
      <table>
        <thead>
          <tr>
            <th>Leave Type</th>
            <th>Acquired</th>
            <th>Taken</th>
            <th>Available</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td class="text-left">Earned Leave</td>
            <td>' || fmt_days(l_el_acquired) || '</td>
            <td>' || fmt_days(l_el_taken) || '</td>
            <td' || CASE WHEN l_el_available < 0 THEN ' class="neg"' END || '>' || fmt_days(l_el_available) || '</td>
          </tr>
          <tr>
            <td class="text-left">Casual Leave</td>
            <td>' || fmt_days(l_cl_acquired) || '</td>
            <td>' || fmt_days(l_cl_taken) || '</td>
            <td' || CASE WHEN l_cl_available < 0 THEN ' class="neg"' END || '>' || fmt_days(l_cl_available) || '</td>
          </tr>
          <tr>
            <td class="text-left">Sick Leave</td>
            <td>' || fmt_days(l_sl_acquired) || '</td>
            <td>' || fmt_days(l_sl_taken) || '</td>
            <td' || CASE WHEN l_sl_available < 0 THEN ' class="neg"' END || '>' || fmt_days(l_sl_available) || '</td>
          </tr>');

    -- Additional leave types (RL, ML, LWP, etc.) with allocation or usage in current year
    FOR o IN (
        SELECT UPPER(TRIM(lt.short_code)) AS short_code,
               MAX(lt.leave_type_name)    AS leave_type_name,
               NVL(SUM(b.allocated_days), 0) AS acquired_days,
               NVL(SUM(b.consumed_days), 0)  AS taken_days,
               NVL(SUM(b.balance_days), 0)   AS available_days
          FROM v_leave_year_balance b
          JOIN leave_types lt
            ON lt.lt_id = b.leave_type_id
         WHERE b.empid = l_emp_id
           AND b.leave_year = l_report_year
           AND UPPER(TRIM(lt.short_code)) NOT IN ('EL', 'CL', 'SL', 'EC')
         GROUP BY UPPER(TRIM(lt.short_code))
        HAVING NVL(SUM(b.allocated_days), 0) <> 0
            OR NVL(SUM(b.consumed_days), 0) <> 0
         ORDER BY MAX(lt.leave_type_name)
    ) LOOP
        sys.htp.p('
          <tr>
            <td class="text-left">' || esc(NVL(o.leave_type_name, o.short_code)) || '</td>
            <td>' || fmt_days(o.acquired_days) || '</td>
            <td>' || fmt_days(o.taken_days) || '</td>
            <td' || CASE WHEN o.available_days < 0 THEN ' class="neg"' END || '>' || fmt_days(o.available_days) || '</td>
          </tr>');
    END LOOP;

    sys.htp.p('
        </tbody>
      </table>
    </div>
    <div>
      <h2>EL Settlement</h2>
      <table>
        <thead>
          <tr>
            <th>Date</th>
            <th>Days</th>
          </tr>
        </thead>
        <tbody>');

    -- EL Settlement rows: Legacy encashment + Native EC consumption
    FOR s IN (
        SELECT settlement_date,
               total_days
          FROM (
              SELECT TRUNC(l.event_date) AS settlement_date,
                     l.source_days       AS total_days,
                     l.source_id         AS sort_id
                FROM hr_el_legacy_event l
               WHERE l.empid = l_emp_id
                 AND l.active_flag = 'Y'
                 AND l.event_kind = 'ENCASHMENT'
              UNION ALL
              SELECT TRUNC(NVL(lc.start_date, lc.consumption_date)) AS settlement_date,
                     lc.consumed_days                               AS total_days,
                     lc.consumption_id                              AS sort_id
                FROM leave_consumption lc
                JOIN leave_types lt
                  ON lt.lt_id = lc.leave_type_id
               WHERE lc.empid = l_emp_id
                 AND UPPER(TRIM(lt.short_code)) = 'EC'
          )
         ORDER BY settlement_date DESC, sort_id DESC
    ) LOOP
        l_settle_count := l_settle_count + 1;
        l_settle_total := l_settle_total + NVL(s.total_days, 0);
        sys.htp.p('
          <tr>
            <td>' || TO_CHAR(s.settlement_date, 'DD-Mon-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || '</td>
            <td>' || fmt_days(s.total_days) || '</td>
          </tr>');
    END LOOP;

    IF l_settle_count = 0 THEN
        sys.htp.p('
          <tr>
            <td colspan="2" class="empty-cell">No EL settlement record</td>
          </tr>');
    ELSIF l_settle_count > 1 THEN
        sys.htp.p('
          <tr class="total-row">
            <td>Total</td>
            <td>' || fmt_days(l_settle_total) || '</td>
          </tr>');
    END IF;

    sys.htp.p('
        </tbody>
      </table>
    </div>
  </div>');

    -- ------------------------------------------------------------------------
    -- Bottom Row: Leave Details (Left) + Leave for Late Attendance (Right)
    -- ------------------------------------------------------------------------
    sys.htp.p('
  <div class="two-col">
    <div>
      <h2>Leave Details</h2>
      <table>
        <thead>
          <tr>
            <th>Start Date</th>
            <th>End Date</th>
            <th>Days</th>
            <th>Leave Type</th>
          </tr>
        </thead>
        <tbody>');

    -- All leaves across all years: Native LEAVE_CONSUMPTION (excl. EC) + Legacy EL LEAVE
    FOR d IN (
        SELECT start_date,
               end_date,
               days,
               leave_type_label
          FROM (
              SELECT TRUNC(NVL(lc.start_date, lc.consumption_date)) AS start_date,
                     TRUNC(NVL(lc.end_date, NVL(lc.start_date, lc.consumption_date))) AS end_date,
                     lc.consumed_days AS days,
                     CASE UPPER(TRIM(lt.short_code))
                         WHEN 'CL' THEN 'Casual'
                         WHEN 'SL' THEN 'Sick'
                         WHEN 'EL' THEN 'Earned'
                         WHEN 'RL' THEN 'Recreation'
                         ELSE NVL(lt.leave_type_name, UPPER(TRIM(lt.short_code)))
                     END AS leave_type_label,
                     lc.consumption_id AS sort_id
                FROM leave_consumption lc
                JOIN leave_types lt
                  ON lt.lt_id = lc.leave_type_id
               WHERE lc.empid = l_emp_id
                 AND UPPER(TRIM(lt.short_code)) <> 'EC'
              UNION ALL
              SELECT TRUNC(l.event_date) AS start_date,
                     TRUNC(NVL(l.end_date, l.event_date)) AS end_date,
                     l.source_days AS days,
                     'Earned' AS leave_type_label,
                     l.source_id AS sort_id
                FROM hr_el_legacy_event l
               WHERE l.empid = l_emp_id
                 AND l.active_flag = 'Y'
                 AND l.event_kind = 'LEAVE'
          )
         ORDER BY start_date DESC, end_date DESC, sort_id DESC
    ) LOOP
        l_detail_count := l_detail_count + 1;
        sys.htp.p('
          <tr>
            <td>' || TO_CHAR(d.start_date, 'DD-Mon-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || '</td>
            <td>' || TO_CHAR(d.end_date, 'DD-Mon-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || '</td>
            <td>' || fmt_days(d.days) || '</td>
            <td>' || esc(d.leave_type_label) || '</td>
          </tr>');
    END LOOP;

    IF l_detail_count = 0 THEN
        sys.htp.p('
          <tr>
            <td colspan="4" class="empty-cell">No leave details found</td>
          </tr>');
    END IF;

    sys.htp.p('
        </tbody>
      </table>
    </div>
    <div>
      <h2>Leave for Late Attendance</h2>
      <table>
        <thead>
          <tr>
            <th>Month/Year</th>
            <th>Days</th>
            <th>Leave Type</th>
          </tr>
        </thead>
        <tbody>');

    -- Monthly Late Attendance Leave: every 3 late days in a calendar month = 1 Casual Leave
    FOR lt_rec IN (
        SELECT TRUNC(ad.attendance_date, 'MM') AS month_start,
               TO_CHAR(TRUNC(ad.attendance_date, 'MM'), 'Mon, YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') AS month_label,
               FLOOR(COUNT(DISTINCT TRUNC(ad.attendance_date)) / 3) AS leave_days,
               'Casual' AS leave_type_label
          FROM attendance_details ad
         WHERE ad.emp_id = l_emp_id
           AND ad.attendance_date < l_as_on_date + 1
           AND UPPER(TRIM(ad.status)) = 'P'
           AND NVL(ad.weekend, 0) = 0
           AND NVL(ad.holiday, 0) = 0
           AND NVL(TRIM(ad.remarks), '#') NOT IN ('Weekly Holiday', 'Govt. Holiday', 'Shifting Holiday')
           AND CASE
                   WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+(\.[0-9]+)?$')
                   THEN TO_NUMBER(TRIM(ad.late_in))
                   WHEN REGEXP_LIKE(TRIM(ad.late_in), '^[0-9]+:[0-9]{1,2}$')
                   THEN TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '^[0-9]+')) * 60
                      + TO_NUMBER(REGEXP_SUBSTR(TRIM(ad.late_in), '[0-9]+$'))
                   ELSE 0
               END > 0
         GROUP BY TRUNC(ad.attendance_date, 'MM')
        HAVING FLOOR(COUNT(DISTINCT TRUNC(ad.attendance_date)) / 3) > 0
         ORDER BY TRUNC(ad.attendance_date, 'MM') DESC
    ) LOOP
        l_late_count := l_late_count + 1;
        sys.htp.p('
          <tr>
            <td>' || esc(lt_rec.month_label) || '</td>
            <td>' || fmt_days(lt_rec.leave_days) || '</td>
            <td>' || esc(lt_rec.leave_type_label) || '</td>
          </tr>');
    END LOOP;

    IF l_late_count = 0 THEN
        sys.htp.p('
          <tr>
            <td colspan="3" class="empty-cell">No late attendance leave</td>
          </tr>');
    END IF;

    sys.htp.p('
        </tbody>
      </table>
    </div>
  </div>
</div>
</div>');
END;
