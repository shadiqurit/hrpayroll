-- ============================================================================
-- Report Calling Dashboard & Permission System
-- File: 00_install.sql
-- Run from SQL*Plus / SQLcl / SQL Developer in the HRMS schema:
--   @00_install.sql
-- ============================================================================

SET DEFINE OFF
PROMPT === [1/3] Installing Schema, Constraints, Triggers, and Views ===
@@01_report_dashboard_schema.sql

PROMPT === [2/3] Installing PKG_REPORT_DASHBOARD ===
@@02_pkg_report_dashboard.sql

PROMPT === [3/3] Seeding Existing Reports and Initial Group Permissions ===
@@03_seed_reports_and_permissions.sql

PROMPT === Verification: Checking Invalid Objects ===
SELECT object_name, object_type, status
  FROM user_objects
 WHERE object_name IN (
       'REPORTS',
       'REPORT_GROUP_PERM',
       'REPORT_EMP_PERM',
       'REPORT_DASHBOARD_ACCESS',
       'REPORT_USER_FAVORITE',
       'REPORT_RUN_LOG',
       'V_REPORT_CATALOG',
       'V_USER_EFFECTIVE_REPORTS',
       'PKG_REPORT_DASHBOARD'
 )
 ORDER BY object_type, object_name;
