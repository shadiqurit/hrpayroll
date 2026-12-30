# Oracle APEX Page 451 — Sick Leave Status for Non-Officer (Year-Wise Log) Setup Guide

PL/SQL Dynamic Content source: [page_451_Sick_Leave_Status_for_Non-Officer.sql](page_451_Sick_Leave_Status_for_Non-Officer.sql)

## 1. Page & Region Setup

1. Open **Page 451** (`Sick Leave Status for Non-Officer`).
   - Optional Security: attach Authorization Scheme **`CAN_ACCESS_REPORT_PAGE`** so direct URL access respects Report Dashboard permissions.
2. Add or update the **Filter Region** (Static Content) with the two page items below.
3. Update the **Report Region**:
   - **Title:** `Sick Leave Status for Non-Officer`
   - **Type:** `PL/SQL Dynamic Content`
   - **PL/SQL Code:** paste the full contents of `Leave/page_451_Sick_Leave_Status_for_Non-Officer.sql`.
   - **Page Items to Submit** (if refreshed via Dynamic Action):
     `P451_YEAR,P451_DEPARTMENT`

## 2. Page Items & Company-Wise LOVs

All data is automatically scoped to the active company via `:G_COM_ID` (`EMPLOYEES.COM_ID = :G_COM_ID`).

### `P451_YEAR` (Required — Year Picker covering Every Year Log)
- **Type:** Select List
- **Label:** `Year`
- **Display Null Value:** `No`
- **Default → Type:** `SQL Query (return single value)` → `SELECT TO_CHAR(SYSDATE, 'YYYY') FROM DUAL`
- **LOV SQL Query** *(dynamically includes every historical year present in `LEAVE_ALLOCATION` / `LEAVE_CONSUMPTION` plus at least the last 10 years)*:
```sql
WITH bounds AS (
    SELECT GREATEST(
               2000,
               LEAST(
                   EXTRACT(YEAR FROM SYSDATE) - 10,
                   NVL((SELECT MIN(allocation_year) FROM leave_allocation WHERE allocation_year BETWEEN 2000 AND EXTRACT(YEAR FROM SYSDATE)), EXTRACT(YEAR FROM SYSDATE)),
                   NVL((SELECT MIN(consum_year)     FROM leave_consumption WHERE consum_year    BETWEEN 2000 AND EXTRACT(YEAR FROM SYSDATE)), EXTRACT(YEAR FROM SYSDATE))
               )
           ) AS min_yr,
           EXTRACT(YEAR FROM SYSDATE) + 1 AS max_yr
      FROM dual
)
SELECT TO_CHAR(max_yr - LEVEL + 1) AS d,
       TO_CHAR(max_yr - LEVEL + 1) AS r
  FROM bounds
CONNECT BY LEVEL <= (max_yr - min_yr + 1)
 ORDER BY 1 DESC
```

### `P451_DEPARTMENT` (Optional — `DEPARTMENTS.ID`)
- **Type:** Select List
- **Label:** `Department`
- **Display Null Value:** `Yes` (`All Departments`)
- **LOV SQL Query:**
```sql
SELECT d.dept_name AS d,
       d.id        AS r
  FROM departments d
 WHERE d.com_id = :G_COM_ID
    OR EXISTS (
         SELECT 1
           FROM employees e
          WHERE e.dept_id = d.id
            AND e.com_id  = :G_COM_ID
       )
 ORDER BY UPPER(d.dept_name)
```

## 3. Buttons (Search / Print)

- **Show Report (`BTN_SEARCH`):** Action = `Submit Page` (or Dynamic Action → `Refresh` Report Region with `P451_YEAR,P451_DEPARTMENT` in Page Items to Submit).
- **Print (`BTN_PRINT`):** Dynamic Action → Execute JavaScript Code:
```javascript
var divToPrint = document.getElementById('divToPrint');
if (divToPrint) {
  var w = window.open('', '_blank');
  w.document.open();
  w.document.write(
    '<!DOCTYPE html><html><head><title>Sick Leave Status for Non-Officer</title></head><body>' +
    divToPrint.innerHTML +
    '</body></html>'
  );
  w.document.close();
  w.focus();
  setTimeout(function () { w.print(); }, 250);
}
```
> All CSS in `page_451_Sick_Leave_Status_for_Non-Officer.sql` is scoped to `.p451` (never `#divToPrint`), so both standalone printing and Page 1000's **Print** modal button preserve borders and A4 portrait layout.

## 4. Run from Report Dashboard (Page 1000)

The Report Dashboard now supports a dedicated **Single Year (`USE_YEAR` / `ITEM_YEAR`)** filter whose dropdown dynamically spans every historical year in `LEAVE_ALLOCATION` / `LEAVE_CONSUMPTION` (at least the last 10 years up to next year).

`LV_SICK_LEAVE_NON_OFFICER` (Page `451`) is registered with:
- **Year (`USE_YEAR = 'R'`)** → `P451_YEAR`
- **Department (`USE_DEPARTMENT = 'O'`)** → `P451_DEPARTMENT`
- **Open Mode:** `PREVIEW` (inline preview modal + print + open in new tab)

### Deployment Steps for Report Dashboard
1. Re-run the idempotent installer in `HRMS` (adds `USE_YEAR` / `ITEM_YEAR`, compiles `PKG_REPORT_DASHBOARD`, and updates the seed):
   ```sql
   @ReportDashboard/00_install.sql
   ```
2. Update **Page 1000** in APEX:
   - Region **Report Center** (PL/SQL Dynamic Content): paste `ReportDashboard/page_1000_report_dashboard.sql`
   - **JavaScript → Function and Global Variable Declaration:** paste `ReportDashboard/page_1000_functions.js`
3. *(Optional, for Admin Report Setup)* Update **Pages 1001 & 1003** from `page_1001_report_master.sql`, `page_1003_report_entry.sql`, and `page_1003_functions.js`.

## 5. Business Logic & Calculation Notes

- **Non-Officer Scope:** Employees in `:G_COM_ID` whose job grade has `JOB_GRADES.GRADE_ORDER >= 15` (Grades 15–20), resolved via `NVL(DESIGNATIONS.GRADE, EMPLOYEES.JOB_ID)`.
- **Every-Year Log Preservation:** For any selected year `:P451_YEAR`, the report includes:
  1. Active Non-Officers (`EMPLOYEES.STATUS = 1`) on roll during that year (`join_date <= 31-DEC-<year>` and `sep_date >= 01-JAN-<year>`), **and**
  2. Any historical/separated Non-Officer (`STATUS = 0`) who has `SL` allocation or consumption records in that year (clearly labeled `(Inactive)` in the `Status` column) so past-year logs never disappear.
- **Full-Year Sick Leave Balance:**
  - **Acquired:** `SUM(LEAVE_ALLOCATION.ALLOCATED_DAYS)` for `LEAVE_TYPES.SHORT_CODE = 'SL'` and `ALLOCATION_YEAR = :P451_YEAR`.
  - **Taken:** `SUM(LEAVE_CONSUMPTION.CONSUMED_DAYS)` for `LEAVE_TYPES.SHORT_CODE = 'SL'` and `NVL(CONSUM_YEAR, EXTRACT(YEAR FROM NVL(START_DATE, CONSUMPTION_DATE))) = :P451_YEAR`.
  - **Available:** `Acquired - Taken` (matches `V_LEAVE_YEAR_BALANCE`, `F_LEAVE_BA`, and Page 449).
- **Columns:** `Empcode` (`EMPLOYEES.EMP_ID`), `Empcode Old` (`EMPLOYEES.EMPNO`), `Employee Name`, `Designation`, `Status` (`T_EMP_TYP.ETYPE`), `Sick Leave (Acquired, Taken, Available)`.
- **Grouping:** Grouped by Department with per-department subtotals and a bottom grand summary bar.
