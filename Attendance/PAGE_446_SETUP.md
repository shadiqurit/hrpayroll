# Oracle APEX Page 446 — Employee Wise Manual Attendance Report

PL/SQL Dynamic Content source: [page_446_manual_attendance_report.sql](page_446_manual_attendance_report.sql)

## 1. Existing Page Items Used (No New Items Needed)

- `:P446_EMLOYEE` (Required — numeric `EMPLOYEES.ID`)
- `:P446_FDATE` (Optional — From Date; leave blank for All Dates)
- `:P446_TDATE` (Optional — To Date; leave blank for All Dates)
- `:G_COM_ID` (Application item — company scoping & company header)
- `:PRINT_TIME` (Optional — falls back to `SYSDATE`)

## 2. Region Setup

1. Open **Page 446** → Report Region (`PL/SQL Dynamic Content`).
2. Replace the PL/SQL Code with the contents of `Attendance/page_446_manual_attendance_report.sql`.
3. If refreshed by Dynamic Action, set **Page Items to Submit** to:
   `P446_EMLOYEE,P446_FDATE,P446_TDATE`

## 3. Fixes Applied Over the Previous Page 446 Version

- **Kept your exact header & logo layout** (`.report-header` with `ipi.png` logo, company `<h1>`, subtitle `Employee Wise Manual Attendance`, `.info` employee grid, 6-column table, and `.footer`).
- **Fixed Date range display:** Now shows actual `:P446_FDATE` to `:P446_TDATE` (or `All Dates` when blank) instead of `:print_time to :print_time`.
- **Fixed hardcoded day count:** Footer now shows the real count of distinct manual attendance days instead of hardcoded `1`.
- **Fixed status & company filtering:** Includes only approved rows (`UPPER(TRIM(status)) IN ('A', 'APPROVED')`) and enforces `:G_COM_ID` isolation (excluding drafts, pending, and rejected requests).
- **Fixed Hours calculation:** Calculates `HH:MI` when both `M_INTIME` and `M_OUTTIME` are present (supports overnight shifts up to 24h) instead of printing `NULL`.
- **Fixed HTML, ordering & date parsing:** Single `<tbody>` instead of one per row, `ORDER BY eff_att_date, id`, safe multi-format date parsing (`DD-MON-YYYY`, `DD-MON-RR`, `YYYY-MM-DD`, etc.), legacy `ATT_DATE IS NULL` fallback, `HTF.ESCAPE_SC` escaping, and `.p446`-scoped CSS so styles never leak into APEX UI and print cleanly via `#divToPrint`.
