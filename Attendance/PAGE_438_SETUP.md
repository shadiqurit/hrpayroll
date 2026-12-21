# Oracle APEX Page 438 — Short Leave / Short Tour List Setup Guide

PL/SQL Dynamic Content source: [page_438_short_leave_tour_report.sql](page_438_short_leave_tour_report.sql)

## 1. Page & Region Setup

1. Create or open **Page 438** (`Short Leave / Short Tour List`).
2. Add a **Filter Region** (Static Content, e.g. `Filters`) with the page items below.
3. Add a **Report Region**:
   - **Title:** `Short Leave / Short Tour List`
   - **Type:** `PL/SQL Dynamic Content`
   - **PL/SQL Code:** paste the full contents of `Attendance/page_438_short_leave_tour_report.sql`.
   - **Page Items to Submit** (if refreshed via Dynamic Action):
     `P438_FROM_DATE,P438_TO_DATE,P438_LOCATION,P438_DEPARTMENT,P438_EMPLOYEE,P438_REQ_CATEGORY`

## 2. Page Items & Company-Wise LOVs

All filters and data automatically scope to the logged-in user's authorized company via `:G_COM_ID` (`EMPLOYEES.COM_ID = :G_COM_ID`).

### `P438_FROM_DATE` & `P438_TO_DATE` (Optional — Date Range)
- **Type:** Date Picker (Format Mask: `DD-MON-YYYY`)
- **Labels:** `From Date` and `To Date`
- Leave both blank for `All Dates`, or set either/both to filter `SHORT_LEAVE_TOUR_REQ.REQ_DATE`.

### `P438_LOCATION` (Optional — `EMPLOYEES.BRANCH_ID` → `BRANCH_DEPO.ID`)
- **Type:** Select List
- **Label:** `Location`
- **Display Null Value:** `Yes` (`All Locations`)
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

### `P438_DEPARTMENT` (Optional — `EMPLOYEES.DEPT_ID` → `DEPARTMENTS.ID`)
- **Type:** Select List
- **Label:** `Department`
- **Display Null Value:** `Yes` (`All Departments`)
- **Cascading LOV → Parent Item(s):** `P438_LOCATION`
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
   AND (:P438_LOCATION IS NULL
        OR EXISTS (
             SELECT 1
               FROM employees e
              WHERE e.dept_id   = d.id
                AND e.com_id    = :G_COM_ID
                AND e.branch_id = TO_NUMBER(:P438_LOCATION)
           ))
 ORDER BY UPPER(d.dept_name)
```

### `P438_EMPLOYEE` (Optional — Single Employee or Leave Blank for All)
- **Type:** Popup LOV
- **Label:** `Employee`
- **Display Null Value:** `Yes` (`All Employees`)
- **Cascading LOV → Parent Item(s):** `P438_LOCATION,P438_DEPARTMENT`
- **LOV SQL Query:**
```sql
SELECT TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name) AS d,
       e.id AS r
  FROM employees e
 WHERE e.com_id = :G_COM_ID
   AND (:P438_LOCATION   IS NULL OR e.branch_id = TO_NUMBER(:P438_LOCATION))
   AND (:P438_DEPARTMENT IS NULL OR e.dept_id   = TO_NUMBER(:P438_DEPARTMENT))
 ORDER BY e.emp_id
```

### `P438_REQ_CATEGORY` (Optional — Short Leave / Short Tour Type Filter)
- **Type:** Select List
- **Label:** `Type`
- **Display Null Value:** `Yes` (`All (Short Leave & Short Tour)`)
- **List of Values → Static Values:**
  - `Short Leave` → `SHORT_LEAVE`
  - `Short Tour` → `SHORT_TOUR`

## 3. Buttons (Search / Clear / Print)

- **Show Report (`BTN_SEARCH`):** Action = `Submit Page` (or Dynamic Action → `Refresh` Report Region with `P438_FROM_DATE,P438_TO_DATE,P438_LOCATION,P438_DEPARTMENT,P438_EMPLOYEE,P438_REQ_CATEGORY` in Page Items to Submit).
- **Print (`BTN_PRINT`):** Action = `Defined by Dynamic Action` → Execute JavaScript Code:
```javascript
var divToPrint = document.getElementById('divToPrint');
if (divToPrint) {
  var w = window.open('', '_blank');
  w.document.open();
  w.document.write(
    '<!DOCTYPE html><html><head><title>Short Leave / Short Tour List</title></head><body>' +
    divToPrint.innerHTML +
    '</body></html>'
  );
  w.document.close();
  w.focus();
  setTimeout(function () { w.print(); }, 250);
}
```
> All CSS inside `page_438_short_leave_tour_report.sql` targets `.p438` (never `#divToPrint`), so `divToPrint.innerHTML` preserves borders, A4 portrait `@page` rules, and repeating headers on print.

## 4. Data & Calculation Notes

- **Source Table:** `SHORT_LEAVE_TOUR_REQ` joined with `EMPLOYEES`, `BRANCH_DEPO`, `DEPARTMENTS`, and `DESIGNATIONS`.
- **Approved Only:** Includes only approved requests (`UPPER(TRIM(STATUS)) IN ('A', 'APPROVED')`), excluding Draft (`D`), Pending (`P`), Rejected (`R`), and Cancelled (`C`) rows.
- **Time & Hours Mapping:** Per `PKG_SHORT_LEAVE_APPROVAL`, `IN_TIME` is **Start time**, `OUT_TIME` is **End time**, and **Hours** displays decimal hours rounded to 2 decimal places without trailing zeros (e.g. `.5`, `2`, `.38`, `3.23`, `1.4`), computed from `(OUT_TIME - IN_TIME) * 1440` with fallback to `DURATION_MINUTES`.
- **Remarks:** Displays `REASON_PURPOSE` (falling back to `COMMENTS`), appending `(DESTINATION_PLACE)` for Short Tours when set and not already mentioned. When viewing both categories (`All`), Short Tour rows are subtly prefixed with `[Short Tour]`.
- **Ordering:** Sorted by Location, Department, Employee Code, Request Date, Start Time, and Request ID so employees stay neatly grouped and records appear chronologically per employee.
