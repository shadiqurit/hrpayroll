# Report Calling Dashboard & Permission System — Oracle APEX Setup Guide

A modern, unified **Report Calling Dashboard** with **User Group + Employee-wise (`ALLOW` / `DENY`) permissions**, **Dashboard visibility control**, **dynamic shared parameter panel**, **inline preview + print**, **favorites**, and **execution audit trail** for Oracle Database + Oracle APEX (`HRMS` schema).

---

## 1. Files Overview (`ReportDashboard/`)

| File | Purpose |
|---|---|
| `00_install.sql` | Master SQL*Plus / SQLcl / SQL Developer installer (`01` → `02` → `03` + validation) |
| `01_report_dashboard_schema.sql` | Extends `REPORTS` idempotently; creates `REPORT_GROUP_PERM`, `REPORT_EMP_PERM`, `REPORT_DASHBOARD_ACCESS`, `REPORT_USER_FAVORITE`, `REPORT_RUN_LOG`, triggers, and views |
| `02_pkg_report_dashboard.sql` | `PKG_REPORT_DASHBOARD` permission engine, APEX URL & parameter mapper, AJAX JSON handlers, and Admin APIs |
| `03_seed_reports_and_permissions.sql` | Registers all Attendance (`408, 435, 437, 445, 446, 455`), Leave (`434, 436, 438, 447, 448, 449, 450, 451`), Payroll (`461, 470, 478, 479, 480`), and HR (`501, 520, 523`) APEX reports with group categories, parameter mappings, and initial `USER_GROUP` permissions |
| `page_1000_report_dashboard.sql` | **Page 1000** PL/SQL Dynamic Content source (HTML markup only, `< 22 KB`) |
| `page_1000_inline.css` | **Page 1000 → CSS → Inline** styles |
| `page_1000_functions.js` | **Page 1000 → JavaScript → Function and Global Variable Declaration** |
| `page_1000_on_load.js` | **Page 1000 → JavaScript → Execute when Page Loads** |
| `page_1000_ajax_callbacks.sql` | **Page 1000** 3 AJAX Callback processes (`RUN_REPORT`, `TOGGLE_FAVORITE`, `GET_FILTER_OPTIONS`) |
| `page_1001_report_master.sql` | **Page 1001** Modern Report Master Setup (PL/SQL Dynamic Content + `page_1001_inline.css`, `page_1001_functions.js`, `page_1001_on_load.js`, `page_1001_ajax_callbacks.sql`) |
| `page_1003_report_entry.sql` | **Page 1003** Modern Report Entry & Parameter Builder (PL/SQL Dynamic Content + `page_1003_inline.css`, `page_1003_functions.js`, `page_1003_on_load.js`, `page_1003_ajax_callbacks.sql`) |
| `PAGE_1001_SETUP.md` | Step-by-step setup guide for modern Pages **1001** & **1003** |
| `page_1002_permission_manager.sql` | **Page 1002** Modern Report & Dashboard Permission Manager (PL/SQL Dynamic Content + `page_1002_inline.css`, `page_1002_functions.js`, `page_1002_on_load.js`, `page_1002_ajax_callbacks.sql`) |
| `PAGE_1002_SETUP.md` | Step-by-step setup guide for modern Page **1002** |
| `98_test_report_permissions.sql` | Automated rollback-safe PL/SQL test suite covering all precedence and parameter rules |

---

## 2. Permission Precedence Model

Permissions are evaluated in strict, predictable order for `EMPLOYEES.ID` (`:USER_ID`) and `COMPANY.ID` (`:G_COM_ID`):

### Report Access (`PKG_REPORT_DASHBOARD.CAN_ACCESS_REPORT`)
1. **Active checks**: Employee (`EMPLOYEES.STATUS = 1`), Report (`STATUS IN ('A','Y','1')`), and optional Company (`REPORTS.COM_ID IS NULL OR = :G_COM_ID`).
2. **Super Admin (`EMPLOYEES.USER_GRP = 1`)**: Automatic full access (`SUPER_ADMIN`).
3. **Employee-Wise Override (`REPORT_EMP_PERM`)** *(within `VALID_FROM`/`VALID_TO`; exact `COM_ID` beats global `NULL`)*:
   - `ACCESS_MODE = 'DENY'` → **Blocked** (`EMPLOYEE_DENY`), even if the employee's `USER_GROUP` has access.
   - `ACCESS_MODE = 'ALLOW'` → **Granted** (`EMPLOYEE_ALLOW`), even if the employee's `USER_GROUP` does not have access.
4. **User Group Permission (`REPORT_GROUP_PERM`)** *(exact `COM_ID` beats global `NULL`)*:
   - `CAN_VIEW = 'Y'` → **Granted** (`GROUP_ALLOW`).
5. Otherwise → **Denied** (`NO_PERMISSION`).

### Dashboard Visibility (`PKG_REPORT_DASHBOARD.CAN_SHOW_DASHBOARD`)
1. **Super Admin (`USER_GRP = 1`)** → Always visible (`SUPER_ADMIN`).
2. **Explicit Employee Rule** in `REPORT_DASHBOARD_ACCESS` (`ALLOW` or `DENY`).
3. **Explicit Group Rule** in `REPORT_DASHBOARD_ACCESS` (`ALLOW` or `DENY`).
4. **Smart Default**: If no explicit dashboard rule exists, the dashboard is automatically shown when the user has **at least 1 permitted dashboard report**, and hidden when they have **0**.

---

## 3. Database Installation

Connect to your `HRMS` schema in SQL Developer / SQLcl / SQL*Plus and run:

```sql
@00_install.sql
```

Optionally verify all permission rules (runs inside a transaction and rolls back its temporary test data cleanly):

```sql
@98_test_report_permissions.sql
```

---

## 4. Oracle APEX Shared Components Setup

### A. Authorization Schemes (`Shared Components → Authorization Schemes`)

Create 3 **PL/SQL Function Returning Boolean** schemes (Evaluation Point: `Once per page view` or `Once per session`):

1. **`CAN_VIEW_REPORT_DASHBOARD`** *(Attach to Page 1000 & Navigation Menu entry)*
   ```sql
   RETURN pkg_report_dashboard.is_dashboard_allowed(
       p_emp_id => TO_NUMBER(:USER_ID),
       p_com_id => CASE WHEN TRIM(:G_COM_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:G_COM_ID)) END
   );
   ```

2. **`CAN_ACCESS_REPORT_PAGE`** *(Attach to individual report pages: 434, 435, 436, 438, 446, 449, etc.)*
   ```sql
   RETURN pkg_report_dashboard.is_page_allowed(
       p_emp_id  => TO_NUMBER(:USER_ID),
       p_page_no => TO_NUMBER(:APP_PAGE_ID),
       p_com_id  => CASE WHEN TRIM(:G_COM_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:G_COM_ID)) END
   );
   ```
   > This prevents unauthorized users from bypassing the dashboard by typing a report URL directly!

3. **`IS_REPORT_ADMIN`** *(Attach to Pages 1001 & 1002 and Admin Navigation entries)*
   ```sql
   RETURN pkg_report_dashboard.is_report_admin_bool(TO_NUMBER(:USER_ID));
   ```
   *(Default admin groups: `1 = Super Admin`, `9 = IT Officer`, `10 = Admin`.)*

### B. Navigation Menu (`Shared Components → Navigation Menu`)
- **Report Dashboard** → Target: Page `1000`, Icon: `fa-bar-chart`, Authorization Scheme: `CAN_VIEW_REPORT_DASHBOARD`.
- **Report Setup** → Target: Page `1001`, Icon: `fa-sliders`, Authorization Scheme: `IS_REPORT_ADMIN`.
- **Report Permissions** → Target: Page `1002`, Icon: `fa-key`, Authorization Scheme: `IS_REPORT_ADMIN`.

### C. Enable Same-Origin Framing for Inline Preview
In **Shared Components → Security Attributes → Browser Security**:
- Set **Embed in Frames** to **`Allow from same origin`**.
- This allows Page 1000's **Inline Preview Modal** (`<iframe>`) to render APEX report pages seamlessly without leaving the dashboard (users can still click **New Tab** or **Full Page** anytime).

---

## 5. Page Setup Instructions

### Page 1000 — Modern Report Calling Dashboard
1. Create a Blank Page **1000** (`Report Calling Dashboard`), Authorization Scheme: `CAN_VIEW_REPORT_DASHBOARD`.
2. Paste page-level CSS & JavaScript (keeps every APEX field well under the 32 KB limit):
   - **Page 1000 → CSS → Inline:** paste `page_1000_inline.css`.
   - **Page 1000 → JavaScript → Function and Global Variable Declaration:** paste `page_1000_functions.js`.
   - **Page 1000 → JavaScript → Execute when Page Loads:** paste `page_1000_on_load.js` (`HRReportDashboard.init();`).
3. Add a Region:
   - **Title:** `Report Center`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** paste full contents of `page_1000_report_dashboard.sql`.
4. Under **Processing → Ajax Callback**, add the 3 processes from `page_1000_ajax_callbacks.sql`:
   - `RUN_REPORT`
   - `TOGGLE_FAVORITE`
   - `GET_FILTER_OPTIONS`

### Pages 1001 & 1003 — Modern Report Master & Report Builder
Follow [PAGE_1001_SETUP.md](PAGE_1001_SETUP.md) to wire **Page 1001** (Report List with live search, AJAX Active/Inactive switch, Duplicate, Delete) and **Page 1003** (Modern Report Builder with Live Card Preview, Icon/Color Pickers, Visual 8-Parameter Matrix + Auto-Fill, Quick Group Grants, and AJAX Save).

### Page 1002 — Modern Report & Dashboard Permission Manager
Follow [PAGE_1002_SETUP.md](PAGE_1002_SETUP.md) to wire **Page 1002** (4-tab AJAX Permission Manager: Group Matrix + Copy, Employee Allow/Deny Overrides with validity dates, Dashboard Visibility Control, and Effective Permission Simulator with 1-click Quick Overrides).

---

## 6. How to Add a New Report in 30 Seconds

1. Open **Page 1001 (Report Setup)** → Click **Create**.
2. Enter **Report Code**, **Report Name**, **Module (`REP_TYP`)**, **Page No** (or External/Jasper URL), **Icon**, and **Badge Color**.
3. For each shared parameter the report accepts, set `USE_*` to `O` (Optional) or `R` (Required) and enter the target page's exact APEX item name in `ITEM_*` (e.g., `ITEM_EMPLOYEE = P460_EMP_ID`).
4. Open **Page 1002 (Report Permissions)** and assign the report to the desired **User Group(s)** or **Employee(s)**.
5. It immediately appears on **Page 1000 (Report Dashboard)** for authorized users with the right parameter fields!
