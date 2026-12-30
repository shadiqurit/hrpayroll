# Oracle APEX Pages 1001 & 1003 — Modern Report Master & Builder Setup Guide

Pages **1001** (Report Master Setup) and **1003** (Report Entry & Parameter Builder) follow the exact same modern, separated architecture as **Page 1000** (`PL/SQL Dynamic Content` + `Inline CSS` + `JS Functions` + `JS On Load` + `AJAX Callbacks`) so every APEX Builder field stays well below the 32 KB limit.

---

## Step 1: Update the Database Package
Re-run [02_pkg_report_dashboard.sql](02_pkg_report_dashboard.sql) (or `@00_install.sql`) in your `HRMS` schema to install the 4 Report Master AJAX procedures:
- `PKG_REPORT_DASHBOARD.AJAX_SAVE_REPORT`
- `PKG_REPORT_DASHBOARD.AJAX_TOGGLE_REPORT_STATUS`
- `PKG_REPORT_DASHBOARD.AJAX_DUPLICATE_REPORT`
- `PKG_REPORT_DASHBOARD.AJAX_DELETE_REPORT`

---

## Step 2: Create Page 1001 — Modern Report Master Setup

1. Create a Blank Page **1001** (`Report Master Setup`), **Authorization Scheme:** `IS_REPORT_ADMIN`.
2. Add a Region:
   - **Title:** `Report Master Setup`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** paste [page_1001_report_master.sql](page_1001_report_master.sql)
3. Paste page-level CSS & JavaScript:
   - **Page 1001 → CSS → Inline:** paste [page_1001_inline.css](page_1001_inline.css)
   - **Page 1001 → JavaScript → Function and Global Variable Declaration:** paste [page_1001_functions.js](page_1001_functions.js)
   - **Page 1001 → JavaScript → Execute when Page Loads:** paste [page_1001_on_load.js](page_1001_on_load.js) (`HRReportMaster.init();`)
4. Under **Page 1001 → Processing → Ajax Callback**, create 3 processes from [page_1001_ajax_callbacks.sql](page_1001_ajax_callbacks.sql):
   - `TOGGLE_STATUS`
   - `DUPLICATE_REPORT`
   - `DELETE_REPORT`

---

## Step 3: Create Page 1003 — Modern Report Entry & Parameter Builder

1. Create a Blank Page **1003** (`Report Builder`, Normal Page), **Authorization Scheme:** `IS_REPORT_ADMIN`.
2. Add 1 Hidden Page Item:
   - **Name:** `P1003_REPORT_ID`
   - **Type:** `Hidden`
   - **Value Protected:** `No` *(or keep `Yes` — Page 1001 passes a checksummed `APEX_PAGE.GET_URL` link)*
3. Add a Region:
   - **Title:** `Report Builder`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** paste [page_1003_report_entry.sql](page_1003_report_entry.sql)
4. Paste page-level CSS & JavaScript:
   - **Page 1003 → CSS → Inline:** paste [page_1003_inline.css](page_1003_inline.css)
   - **Page 1003 → JavaScript → Function and Global Variable Declaration:** paste [page_1003_functions.js](page_1003_functions.js)
   - **Page 1003 → JavaScript → Execute when Page Loads:** paste [page_1003_on_load.js](page_1003_on_load.js) (`HRReportEntry.init();`)
5. Under **Page 1003 → Processing → Ajax Callback**, create 2 processes from [page_1003_ajax_callbacks.sql](page_1003_ajax_callbacks.sql):
   - `SAVE_REPORT`
   - `DELETE_REPORT`

---

## Highlights of What You Get

- **Page 1001 (Report Master Setup):**
  - Matching executive header with live KPIs (**Total**, **Active**, **Inactive**, **Runs 30d**) and quick links to **Dashboard (P1000)**, **Permissions (P1002)**, and **+ New Report (P1003)**.
  - Instant search (`/` shortcut), **All / Active / Inactive** segmented filter, and **Module pills** with live counts.
  - **1-click Active/Inactive switch** (AJAX, zero reload), **Duplicate as Draft** (clones a report and opens Page 1003), **Edit**, and **Delete** with confirmation modal + toast feedback.
- **Page 1003 (Report Entry & Parameter Builder):**
  - Clean 2-column studio with a **Live Dashboard Card Preview** on the right that updates as you type or pick icons/colors.
  - Visual **Color Swatch Picker** & **18-icon Font APEX Picker** (plus custom `fa-*` support).
  - **Target Type Switch** (`Oracle APEX Page` vs `External / Jasper URL` with clickable `{SINGLE_DATE}`, `{FROM_DATE}`, `{YEAR_MONTH}`, `{YEAR}`, `{COM_ID}` placeholder chips).
  - **Visual 9-Parameter Toggle Matrix** (`Hidden / Optional / Required`, including `Year (YYYY)`) that dynamically reveals target `ITEM_*` inputs + **1-click `Auto-Fill Item Names`** button (`P<PageNo>_*`).
  - **Quick User Group Access** pill chips right on the form so newly created reports can be granted to HR / Payroll / Admin in the same save (with full matrix & Employee Allow/Deny overrides on Page 1002).
  - **AJAX Save** (`Create Report` / `Save Changes`, `Save & List`, `Save & New`) with client + server validation.
