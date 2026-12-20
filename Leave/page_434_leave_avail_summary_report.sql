-- ============================================================================
-- Oracle APEX Page 434 - Employee Wise Leave Information (Yearly Summary)
-- Region Type: PL/SQL Dynamic Content
-- ============================================================================
-- Page Items used:
--   :P434_EMPLOYEE   (required) - Numeric EMPLOYEES.ID (matches V_EMP.EMP_ID)
--   :P434_FROM_YEAR  (optional) - 4-digit start year filter (YYYY)
--   :P434_TO_YEAR    (optional) - 4-digit end year filter (YYYY)
--   :PRINT_TIME      (optional) - Formatted print timestamp; falls back to SYSDATE
--
-- Data Sources (HRMS schema):
--   1. Employee Header : V_EMP + EMPLOYEES (JOIN_DATE, COM_ID) + COMPANY (Unit)
--   2. Yearly Summary  :
--        - LEAVE_REQUEST (excluding Draft 'D', Rejected 'R', and EL Encashment 'EC'):
--            * Pending  = LEAVE_STATUS IN ('P', 'F')
--            * Approved = LEAVE_STATUS = 'A'
--        - Unlinked LEAVE_CONSUMPTION (LEAVE_ID IS NULL, excluding 'EC'):
--            * Counted as Approved (and Applied), skipping any row that already
--              matches an approved LEAVE_REQUEST (same employee, leave type,
--              dates, and days) so legacy approved requests posted before
--              LEAVE_ID linking are never double-counted.
--        - Applied = Pending + Approved
--        - Late attendance deductions (LEAVE_FOR_LATE) are intentionally excluded
--          from leave avail applications.
-- ============================================================================
DECLARE
    l_emp_id            NUMBER;
    l_from_year         NUMBER;
    l_to_year           NUMBER;
    l_print_date        VARCHAR2(40);
    l_print_time        VARCHAR2(100);
    l_period_label      VARCHAR2(100);
    l_emp_found         BOOLEAN := FALSE;

    -- Employee header fields
    l_ipi               VARCHAR2(100);
    l_fullname          VARCHAR2(200);
    l_designation       VARCHAR2(200);
    l_department        VARCHAR2(200);
    l_unit_name         VARCHAR2(200);
    l_join_date         DATE;

    -- Summary counters & grand totals
    l_row_count         PLS_INTEGER := 0;
    l_total_applied     NUMBER := 0;
    l_total_pending     NUMBER := 0;
    l_total_approved    NUMBER := 0;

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
    IF TRIM(:PRINT_TIME) IS NOT NULL THEN
        l_print_date := NULL;
        l_print_time := TRIM(:PRINT_TIME);
    ELSE
        l_print_date := TO_CHAR(SYSDATE, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH');
        l_print_time := TO_CHAR(SYSDATE, 'HH12:MI AM', 'NLS_DATE_LANGUAGE=ENGLISH');
    END IF;

    -- Parse optional year range filters
    IF TRIM(:P434_FROM_YEAR) IS NOT NULL AND REGEXP_LIKE(TRIM(:P434_FROM_YEAR), '^[0-9]{4}$') THEN
        l_from_year := TO_NUMBER(TRIM(:P434_FROM_YEAR));
    END IF;
    IF TRIM(:P434_TO_YEAR) IS NOT NULL AND REGEXP_LIKE(TRIM(:P434_TO_YEAR), '^[0-9]{4}$') THEN
        l_to_year := TO_NUMBER(TRIM(:P434_TO_YEAR));
    END IF;

    IF l_from_year IS NOT NULL AND l_to_year IS NOT NULL THEN
        IF l_from_year = l_to_year THEN
            l_period_label := 'Year: ' || l_from_year;
        ELSIF l_from_year < l_to_year THEN
            l_period_label := 'Period: ' || l_from_year || ' - ' || l_to_year;
        END IF;
    ELSIF l_from_year IS NOT NULL THEN
        l_period_label := 'From Year: ' || l_from_year;
    ELSIF l_to_year IS NOT NULL THEN
        l_period_label := 'Up to Year: ' || l_to_year;
    END IF;

    -- ------------------------------------------------------------------------
    -- Shared Styles & Outer Printable Wrapper (#divToPrint)
    -- ------------------------------------------------------------------------
    sys.htp.p('<div id="divToPrint">
<style>
  .leave-avail-report {
    width: 780px;
    margin: 0 auto;
    padding: 20px 28px 28px;
    background: #ffffff;
    color: #000000;
    font-family: Arial, Helvetica, sans-serif;
    box-sizing: border-box;
  }
  .leave-avail-report .top-header {
    display: flex;
    justify-content: space-between;
    align-items: flex-start;
    margin-bottom: 24px;
  }
  .leave-avail-report .report-title {
    font-size: 16px;
    font-weight: 400;
    color: #000000;
    margin: 0;
    line-height: 1.3;
  }
  .leave-avail-report .period-note {
    font-size: 12px;
    color: #444444;
    margin-top: 4px;
  }
  .leave-avail-report .printed-on {
    margin-top: 14px;
    font-size: 13px;
    white-space: nowrap;
  }
  .leave-avail-report .printed-on strong {
    font-weight: 700;
    margin-right: 10px;
  }
  .leave-avail-report .printed-on .ts {
    font-family: "Courier New", Courier, monospace;
    font-size: 13.5px;
    letter-spacing: 0.2px;
  }
  .leave-avail-report .printed-on .ts-time {
    margin-left: 18px;
  }
  .leave-avail-report .emp-info {
    border-collapse: collapse;
    margin-bottom: 34px;
    font-size: 14px;
    line-height: 1.42;
  }
  .leave-avail-report .emp-info td {
    border: 0 !important;
    padding: 1.5px 0;
    vertical-align: top;
    text-align: left;
  }
  .leave-avail-report .emp-info td.lbl {
    width: 150px;
    padding-right: 12px;
    white-space: nowrap;
    color: #000000;
  }
  .leave-avail-report .emp-info td.val {
    max-width: 340px;
    color: #000000;
  }
  .leave-avail-report table.summary-table {
    border-collapse: collapse !important;
    border-spacing: 0 !important;
    width: 500px;
    font-size: 13.5px;
    table-layout: fixed;
  }
  .leave-avail-report table.summary-table th,
  .leave-avail-report table.summary-table td {
    border: 1px solid #000000 !important;
    padding: 3px 8px;
    text-align: center;
    vertical-align: middle;
    line-height: 1.35;
    box-sizing: border-box;
  }
  .leave-avail-report table.summary-table thead th {
    font-weight: 700;
    background: #ffffff;
    padding: 4px 8px;
  }
  .leave-avail-report table.summary-table td.year-cell {
    text-align: right;
    vertical-align: top;
    padding: 3px 4px;
    font-weight: 400;
  }
  .leave-avail-report table.summary-table tr.total-row td {
    font-weight: 700;
    background: #ffffff;
    padding: 4px 8px;
  }
  .leave-avail-report table.summary-table tr.total-row td.total-label {
    border: 0 !important;
    text-align: right;
    padding-right: 14px;
    font-weight: 700;
    background: transparent;
  }
  .leave-avail-report .empty-cell {
    color: #555555;
    font-style: italic;
    padding: 10px 8px;
  }
  .leave-avail-report .empty-state {
    text-align: center;
    padding: 24px 16px;
    color: #555555;
    font-size: 13px;
    border: 1px dashed #bbbbbb;
    margin-top: 12px;
  }
  @media print {
    html, body { background: #ffffff; }
    body { padding: 0; margin: 0; }
    .leave-avail-report {
      width: auto;
      margin: 0;
      padding: 8mm 10mm;
      border: 0;
      box-shadow: none;
    }
    .leave-avail-report thead {
      display: table-header-group;
    }
    .leave-avail-report tr {
      page-break-inside: avoid;
      break-inside: avoid;
    }
    .leave-avail-report table.summary-table {
      border-collapse: collapse !important;
      border-spacing: 0 !important;
    }
    .leave-avail-report table.summary-table th,
    .leave-avail-report table.summary-table td {
      border: 1px solid #000000 !important;
      -webkit-print-color-adjust: exact;
      print-color-adjust: exact;
    }
    .leave-avail-report table.summary-table tr.total-row td.total-label {
      border: 0 !important;
    }
  }
</style>
<div class="leave-avail-report page">
  <div class="top-header">
    <div>
      <div class="report-title">Employee Wise Leave Information</div>' ||
      CASE WHEN l_period_label IS NOT NULL
           THEN '<div class="period-note">' || esc(l_period_label) || '</div>'
           ELSE ''
      END || '
    </div>
    <div class="printed-on"><strong>Printed on :</strong><span class="ts">' ||
      CASE WHEN l_print_date IS NOT NULL
           THEN esc(l_print_date) || '<span class="ts-time">' || esc(l_print_time) || '</span>'
           ELSE esc(l_print_time)
      END || '</span></div>
  </div>');

    -- ------------------------------------------------------------------------
    -- Validate Inputs
    -- ------------------------------------------------------------------------
    IF :P434_EMPLOYEE IS NULL OR NOT REGEXP_LIKE(TRIM(:P434_EMPLOYEE), '^[0-9]+$') THEN
        sys.htp.p('  <div class="empty-state">Please select an employee to view the Leave Avail Yearly Summary.</div>');
        sys.htp.p('</div></div>');
        RETURN;
    END IF;

    IF (TRIM(:P434_FROM_YEAR) IS NOT NULL AND l_from_year IS NULL)
       OR (TRIM(:P434_TO_YEAR) IS NOT NULL AND l_to_year IS NULL) THEN
        sys.htp.p('  <div class="empty-state">Please enter a valid 4-digit year (YYYY) for the year filter.</div>');
        sys.htp.p('</div></div>');
        RETURN;
    END IF;

    IF l_from_year IS NOT NULL AND l_to_year IS NOT NULL AND l_from_year > l_to_year THEN
        sys.htp.p('  <div class="empty-state">From Year cannot be greater than To Year.</div>');
        sys.htp.p('</div></div>');
        RETURN;
    END IF;

    l_emp_id := TO_NUMBER(TRIM(:P434_EMPLOYEE));

    -- ------------------------------------------------------------------------
    -- 1. Employee Details (V_EMP + EMPLOYEES + COMPANY for Unit)
    -- ------------------------------------------------------------------------
    FOR e IN (
        SELECT v.emp_id,
               NVL(v.ipi, e.emp_id) AS ipi,
               NVL(v.fullname, TRIM(e.f_name || ' ' || e.l_name)) AS fullname,
               v.designation,
               v.department,
               NVL(c.name, c.code) AS unit_name,
               NVL(e.join_date, v.join_date) AS join_date
          FROM v_emp v
          LEFT JOIN employees e
            ON e.id = v.emp_id
          LEFT JOIN company c
            ON c.id = e.com_id
         WHERE v.emp_id = l_emp_id
    ) LOOP
        l_emp_found   := TRUE;
        l_ipi         := e.ipi;
        l_fullname    := e.fullname;
        l_designation := e.designation;
        l_department  := e.department;
        l_unit_name   := e.unit_name;
        l_join_date   := e.join_date;
    END LOOP;

    IF NOT l_emp_found THEN
        sys.htp.p('  <div class="empty-state">No employee record found for the selected ID.</div>');
        sys.htp.p('</div></div>');
        RETURN;
    END IF;

    sys.htp.p('
  <table class="emp-info">
    <tr><td class="lbl">IPI Staff No :</td><td class="val">' || esc(NVL(l_ipi, '-')) || '</td></tr>
    <tr><td class="lbl">Employee Name :</td><td class="val">' || esc(NVL(l_fullname, '-')) || '</td></tr>
    <tr><td class="lbl">Designation :</td><td class="val">' || esc(NVL(l_designation, '-')) || '</td></tr>
    <tr><td class="lbl">Department :</td><td class="val">' || esc(NVL(l_department, '-')) || '</td></tr>
    <tr><td class="lbl">Unit:</td><td class="val">' || esc(NVL(l_unit_name, '-')) || '</td></tr>
    <tr><td class="lbl">Join Date:</td><td class="val">' ||
      CASE WHEN l_join_date IS NOT NULL
           THEN TO_CHAR(l_join_date, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH')
           ELSE '-'
      END || '</td></tr>
  </table>');

    -- ------------------------------------------------------------------------
    -- 2. Yearly Leave Summary Table (Year | Type | Applied | Pending | Approved)
    -- ------------------------------------------------------------------------
    sys.htp.p('
  <table class="summary-table">
    <colgroup>
      <col style="width: 96px;" />
      <col style="width: 64px;" />
      <col style="width: 114px;" />
      <col style="width: 114px;" />
      <col style="width: 112px;" />
    </colgroup>
    <thead>
      <tr>
        <th>Year</th>
        <th>Type</th>
        <th>Applied</th>
        <th>Pending</th>
        <th>Approved</th>
      </tr>
    </thead>
    <tbody>');

    FOR r IN (
        WITH req_rows AS (
            SELECT lr.leave_id,
                   lr.empid,
                   NVL(lc_link.consum_year, EXTRACT(YEAR FROM lr.l_start_date)) AS leave_year,
                   UPPER(TRIM(COALESCE(lt_posted.short_code, lt.short_code, lr.leave_type))) AS leave_type_code,
                   TRUNC(lr.l_start_date) AS start_date,
                   TRUNC(lr.l_end_date) AS end_date,
                   CASE
                       WHEN UPPER(TRIM(lr.leave_status)) = 'A'
                       THEN NVL(lc_link.consumed_days, NVL(lr.proposed_days, 0))
                       ELSE NVL(lr.proposed_days, 0)
                   END AS days,
                   UPPER(TRIM(lr.leave_status)) AS leave_status
              FROM leave_request lr
              LEFT JOIN leave_consumption lc_link
                ON lc_link.leave_id = lr.leave_id
              LEFT JOIN leave_types lt_posted
                ON lt_posted.lt_id = lc_link.leave_type_id
              LEFT JOIN leave_types lt
                ON TO_CHAR(lt.lt_id) = TRIM(lr.leave_type)
             WHERE lr.empid = l_emp_id
               AND UPPER(TRIM(lr.leave_status)) IN ('P', 'F', 'A')
               AND NVL(lr.proposed_days, 0) > 0
        ),
        combined_rows AS (
            -- Active/Pending ('P', 'F') and Approved ('A') requests (excluding EC)
            SELECT r.leave_year,
                   r.leave_type_code,
                   CASE WHEN r.leave_status IN ('P', 'F') THEN r.days ELSE 0 END AS pending_days,
                   CASE WHEN r.leave_status = 'A'         THEN r.days ELSE 0 END AS approved_days
              FROM req_rows r
             WHERE r.leave_type_code <> 'EC'
            UNION ALL
            -- Unlinked LEAVE_CONSUMPTION (LEAVE_ID IS NULL, excluding EC),
            -- excluding rows that already match an approved LEAVE_REQUEST
            SELECT NVL(lc.consum_year, EXTRACT(YEAR FROM NVL(lc.start_date, lc.consumption_date))) AS leave_year,
                   UPPER(TRIM(lt.short_code)) AS leave_type_code,
                   0 AS pending_days,
                   NVL(lc.consumed_days, 0) AS approved_days
              FROM leave_consumption lc
              JOIN leave_types lt
                ON lt.lt_id = lc.leave_type_id
             WHERE lc.empid = l_emp_id
               AND lc.leave_id IS NULL
               AND UPPER(TRIM(lt.short_code)) <> 'EC'
               AND NVL(lc.consumed_days, 0) > 0
               AND NOT EXISTS (
                   SELECT 1
                     FROM req_rows r
                    WHERE r.leave_status = 'A'
                      AND r.leave_type_code = UPPER(TRIM(lt.short_code))
                      AND r.days = lc.consumed_days
                      AND r.start_date = TRUNC(NVL(lc.start_date, lc.consumption_date))
                      AND (r.end_date = TRUNC(lc.end_date)
                           OR (lc.end_date IS NULL AND r.start_date = r.end_date))
               )
        ),
        yearly_summary AS (
            SELECT leave_year,
                   leave_type_code,
                   SUM(pending_days + approved_days) AS applied_days,
                   SUM(pending_days)                 AS pending_days,
                   SUM(approved_days)                AS approved_days
              FROM combined_rows
             WHERE (l_from_year IS NULL OR leave_year >= l_from_year)
               AND (l_to_year   IS NULL OR leave_year <= l_to_year)
             GROUP BY leave_year, leave_type_code
            HAVING SUM(pending_days + approved_days) > 0
        )
        SELECT leave_year,
               leave_type_code,
               applied_days,
               pending_days,
               approved_days,
               COUNT(*) OVER (PARTITION BY leave_year) AS year_row_count,
               ROW_NUMBER() OVER (PARTITION BY leave_year ORDER BY leave_type_code) AS year_row_num
          FROM yearly_summary
         ORDER BY leave_year DESC, leave_type_code ASC
    ) LOOP
        l_row_count      := l_row_count + 1;
        l_total_applied  := l_total_applied  + NVL(r.applied_days, 0);
        l_total_pending  := l_total_pending  + NVL(r.pending_days, 0);
        l_total_approved := l_total_approved + NVL(r.approved_days, 0);

        sys.htp.p('      <tr>');
        IF r.year_row_num = 1 THEN
            sys.htp.p('        <td class="year-cell" rowspan="' || r.year_row_count || '">' || r.leave_year || '</td>');
        END IF;
        sys.htp.p(
            '        <td>' || esc(r.leave_type_code) || '</td>' ||
            '<td>' || fmt_days(r.applied_days) || '</td>' ||
            '<td>' || fmt_days(r.pending_days) || '</td>' ||
            '<td>' || fmt_days(r.approved_days) || '</td>' ||
            '</tr>'
        );
    END LOOP;

    IF l_row_count = 0 THEN
        sys.htp.p('      <tr>
        <td colspan="5" class="empty-cell">No leave records found</td>
      </tr>
    </tbody>
  </table>');
    ELSE
        sys.htp.p('    </tbody>
    <tfoot>
      <tr class="total-row">
        <td class="total-label" colspan="2">Total:</td>
        <td>' || fmt_days(l_total_applied) || '</td>
        <td>' || fmt_days(l_total_pending) || '</td>
        <td>' || fmt_days(l_total_approved) || '</td>
      </tr>
    </tfoot>
  </table>');
    END IF;

    sys.htp.p('</div>
</div>');
END;
