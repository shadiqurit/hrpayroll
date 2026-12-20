# Leave allocation, request stages and deletion

## RP recommendation / one higher-tier approval / HRD records

For the company-wise flow using `V_LEAVE_ROLES`, see
[APEX_COMPANY_APPROVAL.md](APEX_COMPANY_APPROVAL.md). Ordinary employee leave
needs optional RP recommendation, then **HOD OR Plant Head**, with no MD step.
HOD leave needs **Plant Head OR MD**; Plant Head leave needs **MD**. Either
eligible final candidate can approve once; other pending alternatives are
cancelled. HRD records after that final decision. All company roles come from
`V_LEAVE_ROLES`. If RP is also a final candidate, that person acts once at the
final role. A person holding several final roles receives only one candidate
entry. STEP_NO groups RP=10, final alternatives=20, HRD=50.
Install `INSTALL_COMPANY_APPROVAL.sql`, replace the old Page 420 history
process, and wire the approval/recording buttons as described there. Page 420
Apply (`CREATE`/`APPLY`) and the default form's `SAVE` save and submit the route.
Clear the submission process's old FORWARD-only button condition and use the
documented request condition so Apply actually runs it. Existing saved drafts
can be opened by their applicant and submitted with Save, Apply, or Forward.
For exact default form settings and process order, see
[PAGE_420_SETUP_BN.md](PAGE_420_SETUP_BN.md). This
replaces the legacy RP/HOD trigger and its hard-coded MD for this workflow.
Use `:USER_ID` (numeric `EMPLOYEES.ID`) for actors and approval inbox filters.
`:G_EMP_ID` is the character employee/IPI code, not a numeric workflow ID.
For the Page 422 APPROVE/REJECT select list and Submit button, see
[PAGE_422_SETUP_BN.md](PAGE_422_SETUP_BN.md).
For HRD's RECORD button and pending/completed recording reports on Page 422,
see [PAGE_422_HRD_SETUP_BN.md](PAGE_422_HRD_SETUP_BN.md).
For the Page 419 applicant report's pending names/roles in its single
`LEAVE_STATUS` display column (Approved after final approval),
use [page_419_leave_request_report.sql](page_419_leave_request_report.sql)
and [PAGE_419_SETUP_BN.md](PAGE_419_SETUP_BN.md).
Final approval now posts consumption once, checks sufficient start-year balance,
and updates the live balance query. HRD recording does not deduct again. Install
the updated installer before replacing the Page 419 report SQL. Setup and
existing-data reconciliation are in
[LEAVE_CONSUMPTION_POSTING_BN.md](LEAVE_CONSUMPTION_POSTING_BN.md).
Run `CHECK_COMPANY_APPROVAL.sql` for diagnostics and `TEST_COMPANY_APPROVAL.sql`
in a test HRMS database for route/state tests. The supplied HOD definition is
saved in `Table/hod.sql`; only HOD assignments with `STATUS = 'ACTIVE'`
(case-insensitive, trimmed) participate in routing.

## Historic EL from the old ERP

For yearly EL allocation from JOIN_DATE, imported carried-balance snapshots,
leave taken, encashment and carry-forward reporting, see
[EL_HISTORY_README.md](EL_HISTORY_README.md). Install the monthly allocation
prerequisites below, then `INSTALL_EL_HISTORY.sql`. `Opening` from LEAVE_DATA
is a balance snapshot; it is not added as another annual entitlement.
LEAVE_DATA stays read-only; source copies, keys and adjustments are stored in
separate HRMS reference and ledger tables.

## Leave allocation: annual SL/CL and monthly EL

Install `UPGRADE_MONTHLY_ALLOCATION.sql` as a SQL*Plus/SQLcl script connected
as HRMS. It adds the employee/type/year unique constraint, supplies missing
global SL/CL/EL/RL leave codes, installs `FN_EL_ENTITLEMENT.sql`,
`FN_LEAVE_ENTITLEMENT.sql`, `P_LEAVE_ALLOCATION.sql`, and
`P_EL_LEAVE_ALLOCATION.sql`, checks compilation, and runs the entitlement tests.
It does not recalculate existing employee allocations. Existing duplicate
allocation rows must be reviewed first; the installer stops without deleting
them. Oracle DDL commits, so finish unrelated transactions before installing.

| Employee category | EL per full year | EL monthly cap |
| --- | ---: | ---: |
| Confirmed, under 60 | 30 | 2.5 |
| Contractual, probation, other employees under 60 | 24 | 2 |
| Any employee aged 60+ | 0 | 0 |

All active employees receive SL 14 and CL 10 per full year. RL has a full-year
quota of 15. The procedure supports either RL for contractual/60+ employees
(`p_rl_all_employees => 0`, the default) or RL for everyone
(`p_rl_all_employees => 1`). Employee types reference numeric `T_EMP_TYP.ID`
values from the supplied `Leave/emp_type_Data.sql`:

| ID | ETYPE in the supplied data | EL per full year under 60 | RL by default |
| ---: | --- | ---: | --- |
| 0 | Reguler | 24 | Age 60+ only |
| 1 | Probation | 24 | Age 60+ only |
| 2 | Confirmed | 30 | Age 60+ only |
| 3 | Contractual | 24 | Yes |
| 4 | Casual | 24 | Age 60+ only |

`P_LEAVE_ALLOCATION` joins `EMPLOYEES.EMP_TYPE` to `T_EMP_TYP.ID` and passes
the numeric ID to `FN_LEAVE_ENTITLEMENT`. The supplied EMPLOYEES DDL uses
VARCHAR2 for EMP_TYPE, so numeric IDs stored as text are supported without
changing the employee column. Text labels such as `CONTRACTUAL` are not valid
references. Missing/invalid types for active employees stop allocation before
any merge instead of silently skipping employees. Other valid IDs in T_EMP_TYP
use EL 24/year and RL only at age 60+, unless RL for all is enabled.

T_EMP_TYP must already exist and contain the reference data before installing
the allocation objects. The supplied data file also contains CREATE TABLE
statements; do not run it against an existing T_EMP_TYP table.

EL uses its own calculation and allocation procedure. Call
`P_EL_LEAVE_ALLOCATION(p_year, p_as_of_date)` for EL only;
`P_LEAVE_ALLOCATION` now allocates SL/CL/RL only by default. The EL procedure
uses the shared merge with `p_el_only => 1` and does not modify other leave types.

EL counts service days separately in each calendar month through the inclusive
`p_as_of_date` (default SYSDATE). The count starts at the later of JOIN_DATE
and the first day of that month, including the joining day. Only months in
`p_year` are included; dates after year end are capped at December 31.

| Service days within the month | Confirmed (ID 2) | Probation/contractual (IDs 1/3) |
| --- | ---: | ---: |
| Before 12 days | 0 | 0 |
| 12 through 23 days | 1 | 1 |
| From 24 days, before monthly cap milestone | 2 | 2 |
| 30 days in 30/31-day months, or 28/29 in February | 2.5 | 2 |

Day 31 does not add another installment. In a leap year February reaches its
confirmed cap on February 29, not February 28. An employee joining partway
through a month receives only the milestones reached by their actual service
days in that month; a month-end run does not grant them the full month by itself.
Other valid employee type IDs retain the 24/year, 2/month rule.

Every run sums the earned amount for each elapsed month and stores that total
in the existing `LEAVE_ALLOCATION` row keyed by employee, EL type, and year.
For a confirmed employee serving from January 1: January 12 = 1,
January 24 = 2, January 30/31 = 2.5, February 12 = 3.5,
February 24 = 4.5, and February 28/29 = 5. Nothing grants 30 days upfront.
A full year reaches 30 for confirmed employees or 24 for the other eligible
types. Reruns replace the cumulative total; they do not add the same earned
leave again. The entitlement calculation itself excludes carry-forward; use
the history module's V_EL_YEAR_BALANCE/V_EL_BALANCE for carried EL balances.

SL and CL are allocated upfront for the selected year to every active employee
type, including employees aged 60+. Employees who joined before January 15
receive the full annual SL 14 and CL 10. This includes all prior-year employees,
including those with more than one year of service, and January 1-14 joiners.
January 15 is excluded from the full-quota cutoff.

Employees joining January 15 or later receive the annual quota prorated by
completed service months remaining from JOIN_DATE through December 31 of
`p_year`. Oracle ADD_MONTHS anniversaries determine completed months; the end
boundary is January 1 of the following year. Allocate this amount as soon as
the employee joins, without waiting for those months to elapse. Allocation
does not increase each month for SL/CL. Missing or future join dates receive
zero. Amounts are rounded to the nearest whole day (`ROUND(..., 0)`).

| Join date in the selected year | Remaining months used | CL upfront | SL upfront |
| --- | ---: | ---: | ---: |
| Prior year or January 1-14 | 12 | 10 | 14 |
| January 15 | 11 | 9 | 13 |
| March 1 | 10 | 8 | 12 |
| April 1 | 9 | 8 | 11 |
| June 1 | 7 | 6 | 8 |
| July 1 | 6 | 5 | 7 |
| December 1 | 1 | 1 | 1 |

RL retains its separate elapsed-completed-service-month proration from the
later of JOIN_DATE and January 1 using Oracle ADD_MONTHS anniversaries,
rounded to the nearest whole day (`ROUND(..., 0)`). Partial months earn nothing
for RL. Six completed months give eligible RL 8.

`T_EMP_TYP.ID = 2` uses the confirmed EL cap when CONF_DATE is on or before
the last service day being evaluated in that calendar month. Earlier months
use the 2-day cap. A confirmed employee with no CONF_DATE uses the confirmed
cap throughout. Historical runs use the current employee type and recorded
CONF_DATE; employee type history is not reconstructed. A missing JOIN_DATE
gives zero allocation. A missing DOB does not exclude EL; complete DOB records
before relying on the age rule.

On or after the 60th birthday, the selected year's EL allocation becomes zero,
including EL earned earlier in that year, as requested. SL and CL continue.
Historical years are evaluated at their own year end rather than today's age.

Example allocating EL only through February 12:

```sql
BEGIN
    HRMS.p_el_leave_allocation(
        p_year => 2026,
        p_as_of_date => DATE '2026-02-12'
    );
END;
/
-- Confirmed employee serving from January 1: yearly ALLOCATED_DAYS = 3.5.
-- Probation/contractual employee serving from January 1: ALLOCATED_DAYS = 3.
-- COMMIT after reviewing, or ROLLBACK to undo.
```

Example allocating annual SL/CL upfront and elapsed RL using the default RL
policy (contractual and age 60+):

```sql
BEGIN
    HRMS.p_leave_allocation(
        p_year => 2026,
        p_as_of_date => DATE '2026-06-30'
    );
END;
/

SELECT e.emp_id, lt.short_code, la.allocated_days, la.allocation_year
  FROM HRMS.leave_allocation la
  JOIN HRMS.employees e ON e.id = la.empid
  JOIN HRMS.leave_types lt ON lt.lt_id = la.leave_type_id
 WHERE la.allocation_year = 2026
 ORDER BY e.emp_id, lt.short_code;

-- COMMIT after reviewing, or ROLLBACK to undo.
```

For RL for everyone, pass `p_rl_all_employees => 1`. Default restricted RL
automatically identifies contractual employees using ID 3; no contractual
type parameter is needed. Use the same RL policy argument for every run.

Run EL allocation daily, or when a current balance is needed, to reflect the
12/24-day milestones and age-60 reset. Run SL/CL allocation at year start and
when employees join; rerunning `P_LEAVE_ALLOCATION` also updates elapsed RL.
No scheduler job is created by the installer. Calling with an earlier date deliberately
recalculates a smaller entitlement; it is not a posting history.
Neither allocation procedure commits internally: APEX/the calling job must
commit successful work. Only `STATUS = 1` employees and active leave codes
participate. Existing consumption and requests are not changed. Allocated
days are gross entitlement, so subtract consumption separately for balances.
If clearing EL leaves consumed EL greater than allocation, retain the
consumption record and show the resulting balance for review.

Company-specific active codes take precedence over global (`COM_ID IS NULL`)
codes. Duplicate effective codes cause an error before the merge. Allocation
uses short codes rather than fixed LT_ID values. The policy function controls
quotas; the existing LEAVE_TYPES.ANNUAL_QUOTA values are not used for these four
codes. If changing an existing leave code's company scope, review its existing
allocations first; historical rows under another LT_ID are not migrated.

Run `TEST_LEAVE_ENTITLEMENT.sql` again for calculation checks; it changes no
business rows. For a database check, rerun the same allocation call in a
transaction and verify the employee/type/year row count and allocated amounts
do not increase. Roll back after verification if this is only a test.

## Leave request stages

`LEAVE_REQUEST.REQUEST_STATUS` is the new stage column:

| Action | REQUEST_STATUS | Meaning |
| --- | --- | --- |
| Save a new request | `D` | Draft |
| Forward | `F` | Forwarded |
| Final approval | `A` | Final |

`LEAVE_STATUS` keeps its existing approval codes. The new column defaults to
`D`. `TRG_LEAVE_REQUEST_STATUS.sql` synchronizes the stage on insert and whenever
`LEAVE_STATUS` changes: `P`/`D` sets draft, `F` sets forwarded, and `A` sets
final. Saving an unchanged status preserves the current stage. Rejected requests
(`R`) keep the forwarded stage and retain their rejection in `LEAVE_STATUS`.

## Installation

For an existing HRMS database, run `UPGRADE_REQUEST_STATUS.sql` as a SQL*Plus or
SQLcl script. It adds the column, populates existing rows, installs the stage
and delete triggers, reinstalls the delete procedure, and refreshes both leave views. Run
this upgrade once. Oracle DDL commits; finish unrelated transactions first.
Existing pending/draft rows become `D`, approved rows become `A`, and all other
rows become `F` so they are outside the draft stage.

For a new database, the table definitions in `Leave/LEAVE_REQUEST.sql` and
`Table/leave_request.sql` already include the column and check constraint.
After creating the tables, install `TRG_LEAVE_REQUEST_STATUS.sql`,
`TRG_LEAVE_REQUEST_DELETE.sql`,
`DELETE_LEAVE_REQUEST.sql`, `V_LEAVE_APPROVAL_STEPS.sql`, and the two leave views.
Do not run the upgrade
against a table that already has the new column.

Both `V_LEAVE_REPORT` and `V_LEAVE_APPROVAL` expose `REQUEST_STATUS` and
`REQUEST_STATUS_TEXT` (`Draft`, `Forwarded`, `Final`).

## APEX save, forward, and final approval

When using the company-wise workflow, use the package calls in
[APEX_COMPANY_APPROVAL.md](APEX_COMPANY_APPROVAL.md) for Forward, Approve,
Reject, and Record. Direct status updates described in this older integration
section do not create or advance its approval history.

For a new request, omit `REQUEST_STATUS` from the insert to use its default
`D`. Do not reset it to `D` every time an existing request is saved. Display it
as a read-only item if needed.

In the existing authorized Forward process, set `LEAVE_STATUS = 'F'` for the
selected `LEAVE_ID`. In the final approval process, set `LEAVE_STATUS = 'A'`.
The database trigger automatically sets `REQUEST_STATUS` to `F` or `A` in the
same transaction. Keep the existing approver checks and history writes in
those processes. The repository contains no APEX save/approval page export;
these processes must be wired in the actual page.

## Delete a leave request

Run `FIX_LEAVE_DELETE.sql` (or both `TRG_LEAVE_REQUEST_DELETE.sql` and
`DELETE_LEAVE_REQUEST.sql`) in the HRMS schema to install the updated trigger
and procedure. It deletes a single request by `LEAVE_ID` at any point **until
final approval**: pending (`P`), draft (`D`), forwarded (`F`, including after
RP recommendation while waiting for HOD/Plant Head/MD), or rejected (`R`) with
`REQUEST_STATUS IN ('D', 'F')`. Once final approved (`LEAVE_STATUS = 'A'` or
`REQUEST_STATUS = 'A'`, or with an `APPROVED` final-approver / `RECORDED` HRD
history row), deletion is blocked.

The procedure locks the request, optionally checks applicant ownership when
`p_actor_id` is passed, deletes every related `LEAVE_APP_HISTORY` row, then
deletes the `LEAVE_REQUEST` row. If deletion fails (including if a linked
`LEAVE_CONSUMPTION` row exists), both deletes are rolled back. The caller
controls the transaction; the procedure does not commit.

## Oracle APEX delete button

Use a Submit button named `DELETE_LEAVE`. Turn off Execute Validations for this
button so required entry fields do not prevent deletion. Create an After Submit
PL/SQL process with **When Button Pressed = DELETE_LEAVE**:

```sql
BEGIN
    HRMS.delete_leave_request(
        p_leave_id => :PXX_LEAVE_ID,
        p_actor_id => :USER_ID
    );
END;
```

Replace `PXX_LEAVE_ID` with the actual page item holding the request ID.
Passing `p_actor_id => :USER_ID` is optional (backwards-compatible with
1-argument calls) and enforces that a user can only delete their own request.
Keep the page's authorization rules on the button and process. Exclude this
button from the normal form DML process so the procedure handles both tables.
Branch to the leave list only on success and clear the form page cache.

Optional button server-side condition (SQL query returning rows):

```sql
SELECT 1
  FROM HRMS.leave_request lr
 WHERE lr.leave_id = :PXX_LEAVE_ID
   AND lr.empid = :USER_ID
   AND UPPER(TRIM(lr.leave_status)) IN ('P', 'D', 'F', 'R')
   AND UPPER(TRIM(lr.request_status)) IN ('D', 'F')
   AND NOT EXISTS (
       SELECT 1
         FROM HRMS.leave_app_history h
        WHERE h.leave_id = lr.leave_id
          AND (
                  (UPPER(TRIM(h.approver_level)) IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
                   AND UPPER(TRIM(h.approval_status)) = 'APPROVED')
               OR (UPPER(TRIM(h.approver_level)) = 'LEAVE_RECORD'
                   AND UPPER(TRIM(h.approval_status)) = 'RECORDED')
              )
   )
```

The procedure and trigger validate these rules again on submit. Use the raw table
codes for the condition, since `V_LEAVE_REPORT.LEAVE_STATUS` returns labels.

For a manual call, use a specific leave ID and commit only after checking the
result:

```sql
BEGIN
    HRMS.delete_leave_request(p_leave_id => :leave_id);
END;
/

SELECT * FROM HRMS.leave_app_history WHERE leave_id = :leave_id;
SELECT * FROM HRMS.leave_request WHERE leave_id = :leave_id;

-- COMMIT;   -- Save the deletion.
-- ROLLBACK; -- Undo the deletion instead.
```

## ORA-02292: child record found

This error means a parent row still has child rows when it is deleted. The
supplied schema defines `LEAVE_APP_HISTORY.LEAVE_ID` as a foreign key to
`LEAVE_REQUEST.LEAVE_ID`. System-generated constraint names vary by database;
run `DIAGNOSE_LEAVE_DELETE.sql` to identify `HRMS.SYS_C0020159` in your database
and list any other tables referencing the request.

If `REQUEST_STATUS` is already installed, run `FIX_LEAVE_DELETE.sql` as a
SQL*Plus or SQLcl script. Do not rerun the column upgrade. The fix installs a
`BEFORE DELETE` trigger on `LEAVE_REQUEST`: it rejects final-approved requests
and deletes related approval history before the parent row is deleted. This also
covers APEX Automatic Row Processing and direct SQL deletes. The existing
delete procedure remains valid; its prior history delete makes the trigger's
history delete a harmless no-op. All work remains in the caller's transaction,
and a failed parent delete rolls back the trigger's history deletion.

The fix installer creates objects only; it does not delete existing requests.
Keep the foreign key enabled. If the diagnostic query identifies a different
child table, that dependency needs to be handled explicitly before deletion;
this fix removes only `LEAVE_APP_HISTORY` rows.
