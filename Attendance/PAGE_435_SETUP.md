# Oracle APEX Page 435 — Monthly Attendance Summary (Location Wise) Setup Guide

PL/SQL Dynamic Content source: [page_435_monthly_attendance_summary.sql](page_435_monthly_attendance_summary.sql)

## 1. Page & Region Setup

1. Create or open **Page 435** (`Monthly Attendance Summary`).
2. Add a **Filter Region** (Static Content, e.g. `Filters`) with the page items below.
3. Add a **Report Region**:
   - **Title:** `Monthly Attendance Summary`
   - **Type:** `PL/SQL Dynamic Content`
   - **PL/SQL Code:** paste the full contents of `Attendance/page_435_monthly_attendance_summary.sql`.
   - **Page Items to Submit** (if refreshed via Dynamic Action): `P435_YEAR_MONTH,P435_LOCATION,P435_DEPARTMENT`

## 2. Page Items & Company-Wise LOVs

All filters and data automatically scope to the logged-in user's authorized company via `:G_COM_ID` (different companies see only their own company name, logo, locations, departments, and attendance data).

### `P435_YEAR_MONTH` (Required)
- **Type:** Select List
- **Label:** `Year Month`
- **Display Extra Values:** `No`
- **Display Null Value:** `No`
- **Default Type:** `PL/SQL Expression` → `TO_CHAR(SYSDATE, 'YYYYMM')`
- **LOV SQL Query:**
```sql
SELECT TO_CHAR(month_dt, 'MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') AS d,
       TO_CHAR(month_dt, 'YYYYMM') AS r
  FROM (
      SELECT DISTINCT TRUNC(ad.attendance_date, 'MM') AS month_dt
        FROM attendance_details ad
       WHERE ad.com_id = :G_COM_ID
      UNION
      SELECT TRUNC(SYSDATE, 'MM') AS month_dt
        FROM dual
  )
 ORDER BY month_dt DESC
```

### `P435_LOCATION` (Optional — `EMPLOYEES.BRANCH_ID` → `BRANCH_DEPO.ID`)
- **Type:** Select List
- **Label:** `Location`
- **Display Null Value:** `Yes`
- **Null Display Value:** `All Locations`
- **LOV SQL Query:**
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

### `P435_DEPARTMENT` (Optional — `EMPLOYEES.DEPT_ID` → `DEPARTMENTS.ID`)
- **Type:** Select List
- **Label:** `Department`
- **Display Null Value:** `Yes`
- **Null Display Value:** `All Departments`
- **Cascading LOV → Parent Item(s):** `P435_LOCATION` (so picking Head Office / Factory narrows the departments to that location)
- **LOV SQL Query:**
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
   AND (:P435_LOCATION IS NULL
        OR EXISTS (
               SELECT 1
                 FROM employees e
                WHERE e.dept_id   = d.id
                  AND e.com_id    = :G_COM_ID
                  AND e.branch_id = TO_NUMBER(:P435_LOCATION)
           ))
 ORDER BY UPPER(d.dept_name)
```

## 3. Buttons (Search / Print)

- **Search / Show Report Button (`BTN_SEARCH`):** Action = `Submit Page` (or Dynamic Action → `Refresh` Report Region with `P435_YEAR_MONTH,P435_LOCATION,P435_DEPARTMENT` in Page Items to Submit).
- **Print Button (`BTN_PRINT`):** Action = `Defined by Dynamic Action` → Execute JavaScript Code:
```javascript
var divToPrint = document.getElementById('divToPrint');
if (divToPrint) {
  var w = window.open('', '_blank');
  w.document.open();
  w.document.write(
    '<!DOCTYPE html><html><head><title>Monthly Attendance Summary</title></head><body>' +
    divToPrint.innerHTML +
    '</body></html>'
  );
  w.document.close();
  w.focus();
  setTimeout(function () { w.print(); }, 250);
}
```
> All CSS inside `page_435_monthly_attendance_summary.sql` targets `.p435` (inside `#divToPrint`), so `divToPrint.innerHTML` preserves borders, landscape A4 `@page` rules, and repeating headers on print.

## 4. Company-Wise Logo Customization

In `page_435_monthly_attendance_summary.sql`, `l_com_name` is loaded automatically from `COMPANY.NAME` using `:G_COM_ID`. If different companies use separate static logo files, update the `CASE l_com_id` block near line 134:

```sql
l_logo_url := CASE l_com_id
    WHEN 1 THEN 'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/ipi.png'
    WHEN 2 THEN 'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/company2.png'
    WHEN 3 THEN 'http://10.30.25.8:9001/ords/hrm/r/103/files/static/v82/api.png'
    ELSE c_default_logo_url
END;
```

## 5. Notes on Calendar Completeness, `TOUR_REQ`, and Day Classification

- **Full Calendar Coverage:** Every active employee in `:G_COM_ID` is evaluated across the full calendar range from month start to `LEAST(month_end, TRUNC(SYSDATE))` (bounded by `JOIN_DATE` / `SEP_DATE`). Even if some or all rows are missing from `ATTENDANCE_DETAILS` (e.g., an employee with 0 attendance rows in November, or someone missing 4 rows in December), they still get the full `Total Days` (30 in Nov, 20 as of Dec 20), with missing dates automatically classified using `T_HOLIDAY` (Govt. Holidays), `OFFICE_SCHEDULE` (Weekly Holidays), `TOUR_REQ`, `LEAVE_REQUEST`/`LEAVE_CONSUMPTION`, or `Absent`.
- **Company Isolation via `EMPLOYEES.COM_ID`:** Company scoping flows from `EMPLOYEES.COM_ID = :G_COM_ID`, so attendance/leave/tour/short-leave records are matched cleanly by `EMP_ID` without relying on `COM_ID` on child tables (such as `LEAVE_REQUEST`, which has no `COM_ID`).
- Full-day Tour reads from `TOUR_REQ` where `UPPER(TRIM(tour_status)) IN ('A', 'APPROVED')`. If you later upgrade `TOUR_REQ` with a multi-step approval workflow (like `LEAVE_REQUEST` / `SHORT_LEAVE_TOUR_REQ`), keeping `TOUR_STATUS = 'A'` for final-approved tours ensures Page 435 continues working without changes.
- Every day is classified into exactly one mutually exclusive bucket in priority order: **Present (`P`) → Holiday (`W`/`G`/`H` / `T_HOLIDAY` / `OFFICE_SCHEDULE`) → Tour → Leave → Absent**, guaranteeing `Present + Absent Days + Leave Days + Tour + Holiday = Total Days`.
- `Total SLeave` and `Total STour` count approved (`STATUS = 'A'`) rows in `SHORT_LEAVE_TOUR_REQ` for `SHORT_LEAVE` and `SHORT_TOUR` respectively within the report period.
