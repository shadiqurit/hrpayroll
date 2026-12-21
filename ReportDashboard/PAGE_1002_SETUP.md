# Oracle APEX Page 1002 — Modern Report & Dashboard Permission Manager Setup Guide

Page **1002** follows the same modern, separated architecture as Pages **1000**, **1001**, and **1003** (`PL/SQL Dynamic Content` + `Inline CSS` + `JS Functions` + `JS On Load` + `AJAX Callbacks`) with zero page reloads and all fields comfortably under Oracle APEX's 32 KB limit.

---

## Step 1: Update the Database Package
Re-run [02_pkg_report_dashboard.sql](02_pkg_report_dashboard.sql) (or `@00_install.sql`) in your `HRMS` schema so the 8 Page 1002 AJAX procedures are compiled:
- `AJAX_GET_GROUP_PERMS`, `AJAX_SAVE_GROUP_PERMS`, `AJAX_COPY_GROUP_PERMS`
- `AJAX_SAVE_EMP_PERM`, `AJAX_DELETE_EMP_PERM`
- `AJAX_SAVE_DASH_ACCESS`, `AJAX_DELETE_DASH_ACCESS`
- `AJAX_SIMULATE_USER`

---

## Step 2: Create Page 1002 in Oracle APEX

1. Create a Blank Page **1002** (`Report & Dashboard Permissions`), **Authorization Scheme:** `IS_REPORT_ADMIN`.
2. Add a Region:
   - **Title:** `Report & Dashboard Permissions`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** paste [page_1002_permission_manager.sql](page_1002_permission_manager.sql)
3. Paste page-level CSS & JavaScript:
   - **Page 1002 → CSS → Inline:** paste [page_1002_inline.css](page_1002_inline.css)
   - **Page 1002 → JavaScript → Function and Global Variable Declaration:** paste [page_1002_functions.js](page_1002_functions.js)
   - **Page 1002 → JavaScript → Execute when Page Loads:** paste [page_1002_on_load.js](page_1002_on_load.js) (`HRReportPerms.init();`)
4. Under **Page 1002 → Processing → Ajax Callback**, create the 8 single-line processes from [page_1002_ajax_callbacks.sql](page_1002_ajax_callbacks.sql):
   - `LOAD_GROUP_PERMS`
   - `SAVE_GROUP_PERMS`
   - `COPY_GROUP_PERMS`
   - `SAVE_EMP_PERM`
   - `DELETE_EMP_PERM`
   - `SAVE_DASH_ACCESS`
   - `DELETE_DASH_ACCESS`
   - `SIMULATE_USER`

---

## What's Inside the 4 Tabs

1. **User Group Permissions:** Click any User Group on the left to load its reports immediately; toggle visual report tiles, filter by search, scope by **All Companies** or a specific Company, **Select All / Clear**, **Copy from another Group**, and save via AJAX.
2. **Employee Overrides (`ALLOW` / `DENY`):** Search any active employee, pick a report, choose **ALLOW** (grant extra report) or **DENY** (revoke a group-granted report), optionally set `Valid From` / `Valid To` dates, and Edit or Remove overrides live with zero page refresh.
3. **Dashboard Visibility Control:** Force-hide (`DENY`) or force-show (`ALLOW`) Page 1000 for any User Group or specific Employee (when no explicit rule exists, users with ≥ 1 permitted report automatically see the dashboard).
4. **Effective Permission Simulator:** Pick any employee (+ optional company) to inspect their exact **Dashboard Verdict** (`ALLOWED` / `DENIED` + reason code) and **Report-by-Report Precedence Reason** (`SUPER_ADMIN`, `EMPLOYEE_ALLOW`, `EMPLOYEE_DENY`, `GROUP_ALLOW`, `NO_PERMISSION`), with **1-click Quick Allow / Quick Deny** override buttons right on each row.
