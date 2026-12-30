# Oracle APEX Page 437 — Late Attendance Details Report Setup Guide

PL/SQL Dynamic Content source: [page_437_late_attendance_details.sql](page_437_late_attendance_details.sql)

## 1. Page & Region Setup

1. Create or open **Page 437** (`Late Attendance Details`).
2. Add a **Filter Region** (Static Content, e.g. `Filters`) with the page items below.
3. Add a **Report Region**:
   - **Title:** `Late Attendance Details`
   - **Type:** `PL/SQL Dynamic Content`
   - **PL/SQL Code:** paste the full contents of `Attendance/page_437_late_attendance_details.sql`.
   - **Page Items to Submit** (if refreshed via Dynamic Action):
     `P437_EMPLOYEE,P437_FROM_DATE,P437_TO_DATE`

## 2. Page Items & Company-Wise LOV

### `P437_EMPLOYEE` (Required — numeric `EMPLOYEES.ID`)
- **Type:** Popup LOV
- **Label:** `Employee`
- **LOV SQL Query:**
```sql
SELECT TRIM(e.emp_id) || ' - ' || TRIM(e.f_name || ' ' || e.l_name) AS d,
       e.id AS r
  FROM employees e
 WHERE (:G_COM_ID IS NULL OR e.com_id = :G_COM_ID)
 ORDER BY e.emp_id
```

### `P437_FROM_DATE` & `P437_TO_DATE` (Optional — Date Range)
- **Type:** Date Picker (Format Mask: `DD-MON-YYYY`)
- **Labels:** `From Date` and `To Date`
- Leave both blank for `All Dates`, or set a date range to filter attendance details and Attendance Summary.

## 3. Buttons (Search / Print)

- **Show Report (`BTN_SEARCH`):** Action = `Submit Page` (or Dynamic Action → `Refresh` Report Region with `P437_EMPLOYEE,P437_FROM_DATE,P437_TO_DATE` in Page Items to Submit).
- **Print (`BTN_PRINT`):** Action = `Defined by Dynamic Action` → Execute JavaScript Code:
```javascript
var divToPrint = document.getElementById('divToPrint');
if (divToPrint) {
  var w = window.open('', '_blank');
  w.document.open();
  w.document.write(
    '<!DOCTYPE html><html><head><title>Late Attendance Details</title></head><body>' +
    divToPrint.innerHTML +
    '</body></html>'
  );
  w.document.close();
  w.focus();
  setTimeout(function () { w.print(); }, 250);
}
```
> All CSS inside `page_437_late_attendance_details.sql` targets `.p437` (never `#divToPrint`), so both standalone printing and Page 1000's **Print** modal button preserve borders and A4 portrait layout cleanly.

## 4. Register in Report Dashboard (Page 1000)

`ReportDashboard/03_seed_reports_and_permissions.sql` has been updated to register `ATT_LATE_DETAILS` on **Page 437** (`P437_EMPLOYEE`, `P437_FROM_DATE`, `P437_TO_DATE`). Re-run `ReportDashboard/03_seed_reports_and_permissions.sql` (it is idempotent) to add the report and default user group permissions to your database.

## 5. Calculation & Grace Time Rules

- **10-Minute Grace Time Excluded:** Consistent with `HRMS.P_ATT_UPDATE_DETAILS`, arrivals within 10 minutes of `REGULAR_IN_TIME` (`<= 10` minutes) are treated as `0` (not late). Arrivals strictly greater than 10 minutes (`> 10` minutes) keep their full late minutes (e.g. `08:14 AM` for an `08:00 AM` shift shows `14`).
- **Detail Table Filter:** Only working days with effective `Late IN > 0` are rendered (holidays/weekends are excluded even if punched).
- **Attendance Summary:** Computed in the same single scan across the full selected period (`Total Present`, `Total Leave`, `Total Absent`, `Total Tour`, `Total Late IN`, `Total Early Out`), guaranteeing `Total Late IN` always matches the rendered late rows and `Total Early Out` reflects all working days with `Early OUT > 0` in the period.
