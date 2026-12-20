# Oracle APEX Page 436 — Leave Availed Report (Month-Wise / Date-Range-Wise) Setup Guide

PL/SQL Dynamic Content source: [page_436_leave_availed_report.sql](page_436_leave_availed_report.sql)

## 1. Page & Region Setup

1. Create or open **Page 436** (`Leave Availed Report`).
2. Add a **Filter Region** (Static Content) with the items below.
3. Add a **Report Region**:
   - **Title:** `Leave Availed Report`
   - **Type:** `PL/SQL Dynamic Content`
   - **PL/SQL Code:** paste the full contents of `Leave/page_436_leave_availed_report.sql`.
   - **Page Items to Submit** (if refreshed via Dynamic Action): `P436_YEAR_MONTH,P436_FROM_DATE,P436_TO_DATE,P436_LOCATION,P436_DEPARTMENT,P436_EMPLOYEE`

## 2. Period Mode (Month-Wise OR Date Range)

- Enter **`P436_FROM_DATE` & `P436_TO_DATE`** for any custom date range (e.g., `01-MAY-25` to `30-JUN-25`). When either date is filled, Date Range mode takes priority over `P436_YEAR_MONTH`.
- Or leave the two date pickers blank and select **`P436_YEAR_MONTH`** for a single-month report (e.g., `MAY-2025` → `01-MAY-25` to `31-MAY-25`).

## 3. Page Items & Company-Wise LOVs

All filters and data automatically scope to the logged-in user's authorized company via `:G_COM_ID` (`EMPLOYEES.COM_ID = :G_COM_ID`).

### `P436_YEAR_MONTH` (Optional — Month-Wise Picker)
- **Type:** Select List
- **Label:** `Month`
- **Display Null Value:** `Yes` (`-- Select Month --`)
- **LOV SQL Query:**
```sql
SELECT TO_CHAR(month_dt, 'MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') AS d,
       TO_CHAR(month_dt, 'YYYYMM') AS r
  FROM (
      SELECT ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -(LEVEL - 1)) AS month_dt
        FROM dual
     CONNECT BY LEVEL <= 36
  )
 ORDER BY month_dt DESC
```

### `P436_FROM_DATE` & `P436_TO_DATE` (Optional — Date Range)
- **Type:** Date Picker (Format Mask: `DD-MON-YYYY`)
- **Labels:** `From Date` and `To Date`

### `P436_LOCATION` (Optional — `EMPLOYEES.BRANCH_ID` → `BRANCH_DEPO.ID`)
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

### `P436_DEPARTMENT` (Optional — `EMPLOYEES.DEPT_ID` → `DEPARTMENTS.ID`)
- **Type:** Select List
- **Label:** `Department`
- **Display Null Value:** `Yes` (`All Departments`)
- **Cascading LOV → Parent Item(s):** `P436_LOCATION`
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
   AND (:P436_LOCATION IS NULL
        OR EXISTS (
             SELECT 1
               FROM employees e
              WHERE e.dept_id   = d.id
                AND e.com_id    = :G_COM_ID
                AND e.branch_id = TO_NUMBER(:P436_LOCATION)
           ))
 ORDER BY UPPER(d.dept_name)
```

### `P436_EMPLOYEE` (Optional — Single Employee or Leave Blank for All)
- **Type:** Popup LOV
- **Label:** `Employee`
- **Display Null Value:** `Yes` (`All Employees`)
- **Cascading LOV → Parent Item(s):** `P436_LOCATION,P436_DEPARTMENT`
- **LOV SQL Query:**
```sql
SELECT TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name) AS d,
       e.id AS r
  FROM employees e
 WHERE e.com_id = :G_COM_ID
   AND (:P436_LOCATION   IS NULL OR e.branch_id = TO_NUMBER(:P436_LOCATION))
   AND (:P436_DEPARTMENT IS NULL OR e.dept_id   = TO_NUMBER(:P436_DEPARTMENT))
 ORDER BY e.emp_id
```

## 4. Buttons (Search / Clear / Print)

- **Show Report (`BTN_SEARCH`):** Submit Page (or Dynamic Action → Refresh Report Region).
- **Print (`BTN_PRINT`):** Dynamic Action → Execute JavaScript Code:
```javascript
var divToPrint = document.getElementById('divToPrint');
if (divToPrint) {
  var w = window.open('', '_blank');
  w.document.open();
  w.document.write(
    '<!DOCTYPE html><html><head><title>Leave Availed Report</title></head><body>' +
    divToPrint.innerHTML +
    '</body></html>'
  );
  w.document.close();
  w.focus();
  setTimeout(function () { w.print(); }, 250);
}
```

## 5. Calculation Notes

- **Columns:** `Employee code | Employee Name | Designation | SL Days | CL Days | EL Days | Total Leave | EL Encash`.
- **`Total Leave`** = `SL Days + CL Days + EL Days`. **`EL Encash` (`EC`)** is reported in its own column and intentionally excluded from `Total Leave`.
- **Sources (deduplicated):**
  1. Approved `LEAVE_REQUEST` (`LEAVE_STATUS = 'A'`), preferring linked `LEAVE_CONSUMPTION.CONSUMED_DAYS`.
  2. Unlinked `LEAVE_CONSUMPTION` (`LEAVE_ID IS NULL`), skipping any row matching an already-counted approved `LEAVE_REQUEST`.
  3. Active `HR_EL_LEGACY_EVENT` (`EVENT_KIND IN ('LEAVE', 'ENCASHMENT')`) so historical EL leaves and EL encashments appear accurately.
- **Cross-period leaves:** For `SL`/`CL`/`EL` spanning across the start/end of the selected range, only the overlapping days inside `[From Date, To Date]` are counted. For `EC` (lump-sum EL encashment), the full encashed days (e.g., `60`) are shown whenever the encashment date falls inside the range.
