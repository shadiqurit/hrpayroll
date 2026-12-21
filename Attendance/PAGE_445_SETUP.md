# Oracle APEX Page 445 — Daily Attendance Status Report Setup Guide

PL/SQL Dynamic Content source: [dailyAttendance_page_445_report.sql](dailyAttendance_page_445_report.sql)

## 1. Dashboard Mapping Fix (Required Once in Database)

The Report Dashboard seed originally registered Page 445's single-date item as `P445_ATT_DATE`, whereas Page 445 uses `P445_DATE`. `ReportDashboard/03_seed_reports_and_permissions.sql` has been updated to `P445_DATE`.

If you already installed the Report Dashboard in your database, run this one-time update (or change **Item Single Date** to `P445_DATE` on **Page 1001 → Report Setup**):

```sql
UPDATE reports
   SET item_single_date = 'P445_DATE',
       upd_date         = SYSDATE
 WHERE UPPER(TRIM(report_code)) = 'ATT_DAILY_STATUS';
COMMIT;
```

## 2. Page 445 Region & Items Setup

1. Open **Page 445** (`Daily Attendance Status`).
2. Ensure these Page Items exist (matching the Report Dashboard on Page 1000):
   - **`P445_DATE`** (Required — Date Picker, Format Mask: `DD-MON-YYYY`, Default: `SYSDATE`)
   - **`P445_LOCATION`** (Optional — Select List, Display Null Value: `Yes` / `All Locations`)
   - **`P445_DEPARTMENT`** (Optional — Select List, Display Null Value: `Yes` / `All Departments`, Cascading Parent: `P445_LOCATION`)
   - *(`P445_SECTION` is optional — if present on Page 445, it is read safely via `APEX_UTIL.GET_SESSION_STATE` and shown in the group header; if absent, it is ignored cleanly.)*
3. Open the **Report Region** (`PL/SQL Dynamic Content`):
   - Replace the **PL/SQL Code** with the full contents of `Attendance/dailyAttendance_page_445_report.sql`.
   - If refreshed via Dynamic Action, set **Page Items to Submit** to:
     `P445_DATE,P445_LOCATION,P445_DEPARTMENT`

### Company-Wise LOVs for Standalone Use on Page 445

#### `P445_LOCATION` (`BRANCH_DEPO.ID` → `EMPLOYEES.BRANCH_ID`)
```sql
SELECT CASE
         WHEN TRIM(b.code) IS NOT NULL AND TRIM(b.name) IS NOT NULL
              AND UPPER(TRIM(b.code)) <> UPPER(TRIM(b.name))
         THEN TRIM(b.code) || ' - ' || TRIM(b.name)
         ELSE NVL(TRIM(b.name), TRIM(b.code))
       END AS d,
       b.id AS r
  FROM branch_depo b
 WHERE EXISTS (
         SELECT 1
           FROM employees e
          WHERE e.branch_id = b.id
            AND e.com_id    = :G_COM_ID
       )
 ORDER BY UPPER(NVL(TRIM(b.name), TRIM(b.code)))
```

#### `P445_DEPARTMENT` (`DEPARTMENTS.ID` → `EMPLOYEES.DEPT_ID`)
```sql
SELECT d.dept_name AS d,
       d.id        AS r
  FROM departments d
 WHERE (d.com_id = :G_COM_ID
        OR EXISTS (
             SELECT 1
               FROM employees e
              WHERE e.dept_id = d.id
                AND e.com_id  = :G_COM_ID
           ))
   AND (:P445_LOCATION IS NULL
        OR EXISTS (
             SELECT 1
               FROM employees e
              WHERE e.dept_id   = d.id
                AND e.com_id    = :G_COM_ID
                AND e.branch_id = TO_NUMBER(:P445_LOCATION)
           ))
 ORDER BY UPPER(d.dept_name)
```

## 3. Print Button (Optional Standalone Button)

```javascript
var divToPrint = document.getElementById('divToPrint');
if (divToPrint) {
  var w = window.open('', '_blank');
  w.document.open();
  w.document.write(
    '<!DOCTYPE html><html><head><title>Daily Attendance Status</title></head><body>' +
    divToPrint.innerHTML +
    '</body></html>'
  );
  w.document.close();
  w.focus();
  setTimeout(function () { w.print(); }, 250);
}
```
> All CSS inside `dailyAttendance_page_445_report.sql` is scoped to `.p445` inside `#divToPrint`, so both standalone printing and Page 1000's **Print** modal button preserve borders and A4 portrait layout cleanly.

## 4. Root Causes Fixed Over Previous Page 445

1. **Dashboard Item Mismatch (`ERR-1002`):** Fixed `03_seed_reports_and_permissions.sql` from `P445_ATT_DATE` to `P445_DATE`, and added a safe `APEX_UTIL.GET_SESSION_STATE('P445_ATT_DATE')` fallback inside Page 445.
2. **Optional Filters Returned 0 Rows / `ORA-01422`:** Previous queries used `dept_id = :P445_DEPARTMENT AND location_id = :P445_LOCATION` and `SELECT DISTINCT ... INTO` without handling `TOO_MANY_ROWS` or `NULL`. Location and Department are now truly optional, grouping cleanly by Location & Department with per-group summaries plus an Overall Summary when multiple groups appear.
3. **Date Format Failures (`ORA-01858` / `ORA-01843`):** Replaced raw `attdate = :P445_DATE` with multi-format `parse_date()` supporting `DD-MON-YYYY`, `DD-MON-RR`, `YYYY-MM-DD`, `DD/MM/YYYY`, etc., and sargable date range filtering.
4. **Numeric Conversion Crash on `LATE_IN` / `EARLY_OUT` (`ORA-01722`):** Replaced unsafe `late > 0` / `early > 0` comparisons with `REGEXP_LIKE` parsing that handles both numeric minutes (`18`) and `HH:MI` strings (`0:25`).
5. **Removed Legacy `v_dept_attw` Dependency & Added Company Isolation (`:G_COM_ID`):** Now queries authoritative base tables (`EMPLOYEES`, `BRANCH_DEPO`, `DEPARTMENTS`, `DESIGNATIONS`, `ATTENDANCE_DETAILS`, `ATT_DEVICES`, `ATT_MCDATA`, `T_HOLIDAY`, `OFFICE_SCHEDULE`, `LEAVE_REQUEST`, `LEAVE_CONSUMPTION`, `TOUR_REQ`) with strict `:G_COM_ID` scoping and consistent status classification (`P → W/G/H → T → L → A`).
6. **Accurate Summary Counts & Valid HTML:** Summary counts are accumulated directly from the rendered rows (eliminating the `emp_status = 1` mismatch and extra query), all text is escaped with `HTF.ESCAPE_SC`, and header tags always close cleanly even on empty results.
