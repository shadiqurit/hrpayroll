# Leave application, one final approval, and HRD records

The workflow is **optional RP recommendation → ONE eligible higher-tier
approval → HRD recording**, with company-aware routing matching
`PKG_SHORT_LEAVE_APPROVAL`. Final candidates in the same group (when more than
one applies) are alternatives, not a sequence. The first final approval resolves
the request and cancels any unused alternative step. Rejection also resolves the
request and cancels all other open steps. HRD records the result after a final
approval.

### Company-Aware Routing Policy

| Company | Applicant / setup | Route |
| --- | --- | --- |
| `COM_ID = 3` (Factory / Plant / API) | Ordinary employee or HOD (default) | Optional RP recommendation → **Plant Head** → HRD record |
| `COM_ID = 3` (Factory / Plant / API) | Employee/HOD whose RP is MD | **MD** → HRD record |
| `COM_ID = 3` (Factory / Plant / API) | Plant Head applying for own leave | **MD** → HRD record |
| `COM_ID IN (1, 2)` (Head Office & others) | Ordinary employee with HOD | Optional RP recommendation → **HOD** only (never bypasses HOD to Plant Head) → HRD record |
| `COM_ID IN (1, 2)` (Head Office & others) | Ordinary employee whose RP is Plant Head | **Plant Head** → HRD record |
| `COM_ID IN (1, 2)` (Head Office & others) | Ordinary employee whose RP is MD | **MD** → HRD record |
| `COM_ID IN (1, 2)` (Head Office & others) | Ordinary employee with no HOD for dept | Optional RP recommendation → **Plant Head** (if configured, else **MD**) → HRD record |
| `COM_ID IN (1, 2)` (Head Office & others) | HOD applying for own leave (RP is Plant Head or MD) | **Plant Head** or **MD** based on RP → HRD record |
| `COM_ID IN (1, 2)` (Head Office & others) | HOD applying for own leave (no RP / other RP) | Optional RP → **Plant Head OR MD** (configured roles) → HRD record |
| `COM_ID IN (1, 2)` (Head Office & others) | Plant Head applying for own leave | **MD** → HRD record |

A distinct RP recommends first (this does not make the request final). If RP is
also the final approver (e.g. RP is HOD, Plant Head, or MD), the separate RP
step is collapsed so that person acts once at their final role. HOD identity is
recognized from active `HOD` rows (`STATUS IN ('ACTIVE', '1', 'Y')` with active
employee) or active `DEPT_HEAD` in `V_LEAVE_ROLES`. Applicants never approve
their own leave. MD's own leave still needs a separately configured higher
authority; it is not automatically approved.

Shared-role examples for `COM_ID IN (1, 2)` (`A` and `B` are different employees):

| Assignments | Approval sequence before HRD recording |
| --- | --- |
| RP=A, HOD=A | A once as HOD |
| RP=A, HOD=B | A recommends → B as HOD |
| RP=Plant Head, HOD=B | Plant Head once as Plant Head |
| RP=MD, HOD=B | MD once as MD |

If RP is also an eligible final candidate, omit the separate recommendation
and let that person act once at their final role. Final candidates held by the
same employee collapse to their highest role. HRD recording remains separate
even when that employee also approved. Shared roles are combined on submission.

## Sources and existing tables

No new columns are needed in the supplied `LEAVE_REQUEST` and
`LEAVE_APP_HISTORY` tables. `V_LEAVE_APPROVAL_STEPS` derives order from
`APPROVER_LEVEL`: RP=10, HOD/Plant Head/MD=20, HRD=50. STEP_NO is a workflow
group, so multiple final candidates legitimately share 20.
`LEAVE_CONSUMPTION.LEAVE_ID` is added by the consumption upgrade, with a unique
request link. Final approval posts consumption atomically and requires sufficient
start-year allocation. RP recommendation and HRD recording do not post.

- RP: `EMP_RP.EMP_ID`, `REP_PERSON_ID`; active STATUS accepts `ACTIVE`, `1`,
  or `Y`. The table export defaults to `ACTIVE`, while old leave code used `1`.
- HOD: existing `HOD.DEPT_ID` and `HOD.HOD_ID`, preferring an active employee in
  the applicant's company (`UPPER(TRIM(HOD.STATUS)) IN ('ACTIVE', '1', 'Y')` and
  `EMPLOYEES.STATUS = 1`), then a unique cross-company active HOD for the
  department, and falling back to the applicant's active RP if that person holds
  active `DEPT_HEAD` in `V_LEAVE_ROLES`.
- Plant Head, MD, HRD: existing `V_LEAVE_ROLES`, using active roles
  `PLANT_HEAD`, `MANAGING_DIRECTOR`, `LEAVE_RECORD`. A company-specific
  assignment (`COMPANY_ID = applicant COM_ID`) applies only to that company and
  takes precedence; a global assignment (`COMPANY_ID IS NULL`, when no company
  is selected) applies to all companies that do not have a company-specific
  active assignment for that role.

The supplied HOD table definition is saved in `Table/hod.sql` as a reference;
the approval installer does not recreate or modify it. Inactive and null-status
HOD rows (or HOD rows pointing to inactive employees) are ignored. Multiple
active same-company HOD assignments in the same department stop submission for
review. If an active HOD becomes inactive after submission while the request is
still pending (`F`/`F`), its saved pending step requires administrator review
and cannot be approved by the former assignee. Already-approved requests
(`A`/`A`) waiting for HRD `RECORD` remain recordable after a routing policy
update.

Every numeric person ID above is `EMPLOYEES.ID`, not the displayed employee
code `EMPLOYEES.EMP_ID`. Every resolved approver must be an active employee
(`EMPLOYEES.STATUS = 1`). Configured company roles must resolve to one active
employee each; explicit assignments allow shared Plant Head/MD/HRD/HOD/RP
employees across companies. HRD and at least one eligible final candidate are
required. Missing required candidates, duplicate assignments, and inactive
people stop submission.

The route is saved when the default form's Create/Save (`CREATE`/`SAVE`),
Apply (`APPLY`), or Forward (`FORWARD`) is pressed. Save submits an existing
draft too; it is not a draft-only button in this integration. A pending assignment is checked
again against its current source when acting. If roles or the applicant's
company change mid-route, administrator review/reassignment is required.

## Install on the existing HRMS database

Pause leave-page writes while installing and wiring the page. Run as HRMS in
SQL*Plus/SQLcl, with no unrelated uncommitted work:

```sql
@D:\HRPAYROLL\Leave\INSTALL_COMPANY_APPROVAL.sql
@D:\HRPAYROLL\Leave\CHECK_COMPANY_APPROVAL.sql
```

The supplied `REQUEST_STATUS` column already exists, so **do not rerun
`UPGRADE_REQUEST_STATUS.sql`** on these tables. The approval installer:

1. Checks required source columns and duplicate history IDs.
2. Installs sequence-backed ID triggers for both request and history.
3. Adds a primary key on history ID if absent, reinstalls stage synchronization,
   and installs the grouped workflow package and views.
4. Refreshes `V_EMP_LEAVE_TOTAL` to sum all approved requests in a start month.
5. Removes the old insert trigger that created RP/HOD history on draft saves.
6. Upgrades the consumption request link and ID trigger, installs live balance
   calculation, and connects final approval to consumption posting. See
   [LEAVE_CONSUMPTION_POSTING_BN.md](LEAVE_CONSUMPTION_POSTING_BN.md).

Oracle DDL commits. Existing applications and audit history are preserved;
old pending routes are not silently converted. The package matches the saved
candidate set and grouped states to the current policy; incompatible old routes
raise -20820. Review them using the diagnostic script before any controlled
migration; do not delete audit history or reset statuses to force a resubmit.
Compatible Plant Head → MD routes can continue. Completed history remains readable.
Existing sequences are retained, never reset. Do not manually allocate positive
IDs beyond their sequence values without a DBA resynchronizing the sequence.

For new databases, the Leave and Table DDL now refer to the same sequence
trigger scripts. Install the approval package after creating the base tables
and source views. Do not run base table DROP/CREATE exports against existing
business data. HRMS needs direct source grants if RP/HOD/role views are owned
by another schema; synonyms alone do not supply PL/SQL compilation privileges.

## APEX application items

Use the application's existing global items with these meanings:

| Item | Meaning | Use in this workflow |
| --- | --- | --- |
| `G_EMP_ID` | Character employee code / IPI code | Display or code lookup only |
| `USER_ID` | Numeric `EMPLOYEES.ID` of the authenticated employee | Applicant ownership, approval actor, inbox filter |
| `G_COM_ID` | Selected authorized company ID | Company scope |

Populate these server-side through the existing login-to-employee mapping.
Do not convert `G_EMP_ID` to a number or compare it with employee/approver IDs.
Never derive the actor from `P420_EMPID` or `P422_APPROVER_ID`. Protect the
application items against browser assignment and authorize company switching
server-side. Retain page/process authorization.

`LEAVE_REQUEST.EMPID`, `LEAVE_APP_HISTORY.APPROVER_ID`, and `p_actor_id` use
numeric `EMPLOYEES.ID`. For a new own-leave request, default `P420_EMPID` to
`:USER_ID` server-side; if it has an LOV, its return value must be
`EMPLOYEES.ID`. The label can display the character employee/IPI code.

The package is intended for trusted APEX server processes. Do not grant its
actor-parameter API to untrusted database users. The APEX snippets recheck the
stored request and assignment, so hidden approver/page item values do not
authorize an action.

## Page 420: default LEAVE_REQUEST form and report

For a step-by-step Bengali Page Designer guide, see
[PAGE_420_SETUP_BN.md](PAGE_420_SETUP_BN.md). The default table form saves only
`LEAVE_REQUEST`; it needs a separate Execute Code process after form DML to
create the route in `LEAVE_APP_HISTORY`.

1. Replace the old approval-history insert process. Create and Save both save
   and submit the complete route in the same APEX submit. Forward can also
   submit an existing draft.
2. Keep form DML for `CREATE`, `APPLY`, `SAVE`, `FORWARD`. Return the generated primary
   key to `P420_LEAVE_ID`. New rows use the existing defaults `P`/`D`.
   Make both status items query-only and omit them from form DML; the package
   controls workflow status. Make the applicant display-only after loading.
3. Keep the default Submit buttons `CREATE` (Database Action = SQL INSERT
   action, visible when the key is null) and `SAVE` (SQL UPDATE action,
   visible when the key is not null), with normal validations enabled.
   The labels may say Apply/Submit. No button rename is required. A custom
   `APPLY`/`FORWARD` button must also have the correct INSERT or UPDATE
   Database Action when it needs to save form changes. Button **Name**
   determines the request; changing the label does not change the request.
   On form DML set **Return Primary Key(s) after Insert = Yes**. Map the
   form's primary key `LEAVE_ID` to `P420_LEAVE_ID`; do not use MAX(LEAVE_ID).
4. Add `P_420 validate draft.sql` **before form DML**, only for `CREATE`, `APPLY`,
   `SAVE`, `FORWARD`. The file contains this guard:

```sql
DECLARE
    l_count NUMBER;
    l_empid NUMBER;
    l_stage VARCHAR2(1);
    l_status VARCHAR2(10);
BEGIN
    SELECT COUNT(*) INTO l_count FROM employees
     WHERE id = :USER_ID AND status = 1 AND com_id = :G_COM_ID
       AND id = :P420_EMPID;
    IF l_count <> 1 THEN
        RAISE_APPLICATION_ERROR(-20827, 'Applicant must be the logged-in employee in this company.');
    END IF;
    IF :P420_LEAVE_ID IS NOT NULL THEN
        SELECT empid, request_status, leave_status
          INTO l_empid, l_stage, l_status FROM leave_request
         WHERE leave_id = :P420_LEAVE_ID FOR UPDATE;
        IF l_empid <> TO_NUMBER(:USER_ID) OR NVL(l_stage, '#') <> 'D'
           OR NVL(l_status, '#') NOT IN ('P', 'D') THEN
            RAISE_APPLICATION_ERROR(-20828, 'Only your own draft request can be edited.');
        END IF;
    END IF;
END;
```

5. After form DML and before any success branch, run `P_420 insert data.sql`.
   Clear **When Button Pressed** (do not leave it set to FORWARD). Set its
   server-side condition type to **PL/SQL Expression** with:
   `apex_application.g_request IN ('CREATE', 'SAVE', 'APPLY', 'FORWARD')`.
   It validates the saved applicant/company, builds the route,
   marks a distinct RP `PENDING` with finals `WAITING`, or marks all eligible
   final candidates `PENDING` when no distinct RP recommendation is required.
   HRD starts `WAITING`,
   then changes the request to `F`/`F`. Do not swallow errors or commit between
   form DML and this process. A missing role must fail the submit visibly.

### Application saved but missing from the approval inbox

The previous Page 420 process ran only for `FORWARD`. Pressing Apply/CREATE or
SAVE therefore left `P`/`D` with no history, which the approval inbox correctly
excluded. Install the Page 420 process settings above; replacing only the
PL/SQL body while keeping **When Button Pressed = FORWARD** will not fix it.
The page conditions must be wired even after the current policy package is
installed; replacing the package alone does not make the page call it.

For an already saved draft, reopen it as its applicant and press Save, Apply, or
Forward once. Do not update its statuses directly: that does not build a route.
Existing forwarded/approved applications must not be resubmitted.

Verify a specific application after Apply, using its actual ID:

```sql
SELECT lr.leave_id, lr.empid, lr.leave_status, lr.request_status,
       h.approver_level, h.approver_id, h.approval_status, h.com_id
  FROM leave_request lr
  LEFT JOIN v_leave_approval_steps h ON h.leave_id = lr.leave_id
 WHERE lr.leave_id = :leave_id
 ORDER BY h.step_no;
```

Expected: request `F`/`F`, a pending RP or all eligible final candidates pending,
and HRD waiting. Sign in as a pending assignee with the authorized company;
the Page 422 inbox below should show the request. Saving an existing draft
must produce the same route. Reapplying a forwarded request must fail.

This employee form handles the logged-in employee's own applications. HR entry
on behalf of another employee needs its own explicitly authorized server process.

## Page 422: approvals and HRD recording

Use `P422_LEAVE_ID` as a protected selected request ID. Add optional
`P422_COMMENTS` with a 300-byte limit. Approver ID/level/history ID are
display-only. `P422_APPROVAL_STATUS` is an editable action select list with
return values `APPROVE` and `REJECT`; Source = Null, no database column mapping
or stored-status default. Stored history statuses remain `PENDING`, `APPROVED`,
`REJECTED`, etc., and are updated only by the package. Keep report escaping
enabled for names and remarks. For exact settings, see
[PAGE_422_SETUP_BN.md](PAGE_422_SETUP_BN.md).

Create a Submit button named `SUBMIT_ACTION` for the selected approval action,
and separate `RECORD` and `HRD_REJECT` buttons for HRD. Database Action = None for all. Replace the old
"Update the next" process with `P_422 Update the next.sql`. Run it After Submit
with a PL/SQL Expression server-side condition:
`apex_application.g_request IN ('SUBMIT_ACTION', 'RECORD', 'HRD_REJECT')`. Exclude all three
from normal form DML, and remove other direct status/history update processes.
Use one action process so each submit acts once. Let errors reach APEX; do not
use `WHEN OTHERS THEN NULL` or commit before an action succeeds.

Approval inbox query (RP, HOD, Plant Head, MD):

```sql
SELECT a.* FROM v_leave_approval a
 WHERE a.com_id = :G_COM_ID AND a.approver_id = :USER_ID
   AND a.approval_status = 'PENDING'
   AND a.approver_level IN ('RP', 'HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR')
   AND a.leave_status = 'F' AND a.request_status = 'F'
   AND EXISTS (SELECT 1 FROM employees e WHERE e.id = a.empid AND e.com_id = :G_COM_ID)
 ORDER BY a.leave_id, a.step_no;
```

Use this query for the SUBMIT_ACTION button and action select list server-side row condition too,
with `a.leave_id = :P422_LEAVE_ID` and no ORDER BY. The package locks the request,
checks the actor/current assignment and step order again, and allows only
the actor's pending step to act. RP recommendation stays `F`/`F` and activates
the final group. One final HOD/Plant Head/MD approval changes it to `A`/`A`,
cancels the alternative candidate, and activates HRD. Rejection sets `R`/`F`
and cancels all other pending/waiting steps. The parent request lock serializes
simultaneous decisions: a second candidate cannot decide after the first resolves it.

HRD inbox and RECORD button condition:

For full Page 422 setup, see [PAGE_422_HRD_SETUP_BN.md](PAGE_422_HRD_SETUP_BN.md).
Use [page_422_pending_inbox.sql](page_422_pending_inbox.sql) when the existing
report must show both pending approvals and approved leaves awaiting HRD recording.

```sql
SELECT a.* FROM v_leave_approval a
 WHERE a.com_id = :G_COM_ID AND a.approver_id = :USER_ID
   AND a.approver_level = 'LEAVE_RECORD' AND a.approval_status = 'PENDING'
   AND a.leave_status = 'A' AND a.request_status = 'A'
   AND EXISTS (SELECT 1 FROM employees e WHERE e.id = a.empid AND e.com_id = :G_COM_ID)
 ORDER BY a.leave_id;
```

For the button condition add the selected leave ID and omit ORDER BY. Only
show `RECORD` and `HRD_REJECT` in this inbox. Recording changes HRD history to
`RECORDED` with date, employee, and remarks; the request remains approved.
Rejecting by HRD (`HRD_REJECT` -> `take_action(..., p_action => 'REJECT')`, or
post-record via `hrd_reject_request`) works for **any leave type** (paid, unpaid/LWP,
EC, etc.), reverses/deletes the linked `LEAVE_CONSUMPTION` row via
`REVERSE_LEAVE_CONSUMPTION` (restoring live balance immediately), marks
`LEAVE_RECORD` as `REJECTED` (preserving earlier RP/final approval audit history),
and sets `LEAVE_REQUEST` to `R`/`F`. For HRD's completed register use the same
query with `approval_status IN ('RECORDED', 'REJECTED')` (or `'RECORDED'`).

`LEAVE_RECORD` is a role/history step, not a new table. Final approval now posts
`LEAVE_CONSUMPTION` once, linked by LEAVE_ID; HRD records later without another
debit. If the employee applied under the wrong leave type or company policy
disallows the applied type, HRD may select a different active leave type during
`RECORD` (via optional `p_leave_type` on `take_action`, or later via
`pkg_leave_approval.change_leave_type`). `RECLASSIFY_LEAVE_CONSUMPTION` locks
both allocation rows in ascending `LEAVE_TYPE_ID` order, validates target
allocation/balance for paid leave types (`IS_PAID = 'Y'`) while allowing unpaid
leave types (`IS_PAID = 'N'`, e.g. LWP) without allocation, blocks `EC`
reclassification, updates `LEAVE_CONSUMPTION.LEAVE_TYPE_ID` in place (restoring
the original type's live balance automatically), updates `LEAVE_REQUEST.LEAVE_TYPE`
and `APP_LEAVE_TYP` (`OLD -> NEW`), and prepends `[Leave Type Changed: OLD -> NEW]`
to HRD's `LEAVE_APP_HISTORY.COMMENTS`. On Page 422, wire `P422_LEAVE_TYPE` using
`P_422 HRD leave type LOV.sql` and `P_422 HRD leave type default.sql` (see
[PAGE_422_HRD_SETUP_BN.md](PAGE_422_HRD_SETUP_BN.md)). Disable any old separate
APEX consumption INSERT for this workflow.
Allocation totals remain gross; balance = allocation minus consumption. Entire
PROPOSED_DAYS is charged to the start-date year, even for cross-year requests.
An insufficient balance rolls back the final approval and history transition.
`V_EMP_LEAVE_TOTAL` is a request report, attributes each request to its start
month, and preserves the existing SL+CL+EL total and separate EC columns.
Use the allocation/consumption views and `V_EL_BALANCE` for actual balances.

## Verification

Run `CHECK_COMPANY_APPROVAL.sql` for read-only source, role, compilation, and
pending-route checks. Run `TEST_COMPANY_APPROVAL.sql` only in a test HRMS database.
Supply one company and an ordinary employee with one distinct active RP and
HOD. Plant Head, MD, HRD, RP, HOD, and applicant must be distinct active people
in the same test company. The script temporarily changes RP/HOD mappings to exercise
missing and shared-role cases, then rolls them back. It tests either final
candidate winning, HOD/Plant Head applications, RP recommendation/rejection,
one final decision, cancellation of alternatives, premature/unauthorized/repeated
actions, HRD recording, changed assignments, and legacy-route rejection.
Sequence values are consumed, but request/history and temporary mapping changes
roll back. Tests also roll back temporary allocations and posted consumption.
They verify no debit on RP/rejection, one final debit, safe retries, unchanged
HRD recording quantities, insufficient/missing allocation rollback, full start-year
charging across December/January, and unlinked manual duplicate detection.
No live Oracle compilation or execution has been performed here.

Offline SQL regression checks run with Node 24:

```powershell
node D:\HRPAYROLL\Leave\tests\approval_queries.cjs
node D:\HRPAYROLL\Leave\tests\consumption_queries.cjs
```

These execute the package's extracted SQL updates and state-count expressions,
the workflow-group view SELECT, and the Page 419 report in SQLite with Oracle
compatibility substitutions. Eighteen approval/rejection paths plus RP rejection,
invalid group states, alternative cancellation, HRD recording, pending names,
and user isolation passed. They do not compile PL/SQL or execute its route builder,
locking, or rollback behavior; run the Oracle test script for those checks.
Consumption SQL checks also cover type scope/short-code resolution, fractional
and exact balance, missing/insufficient allocation, idempotent posting, unique
request links, existing manual matches, live account totals, and outer transaction
rollback of the actual decision UPDATEs when posting fails.
