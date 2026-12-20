-- ============================================================================
-- Page 486: Server-side Validation for Edit Eligibility, Monthly Quota (Max 3),
--           Date/Time, Reason, and Expense Check
-- Page Designer -> Validations -> Create Validation
-- Validation Name: VAL_SHORT_LEAVE_MONTHLY_LIMIT
-- Type: PL/SQL Function Returning Error Text
-- Associated Item: P486_REQ_DATE
-- Server-side Condition (PL/SQL Expression):
--   apex_application.g_request IN ('CREATE', 'APPLY', 'SAVE', 'SAVE_DRAFT', 'SUBMIT', 'FORWARD')
-- Prerequisite: Recompile 03_PKG_SHORT_LEAVE_APPROVAL.sql (includes validate_request)
-- ============================================================================
BEGIN
    RETURN HRMS.pkg_short_leave_approval.validate_request(
        p_id                => :P486_ID,
        p_company_id        => :G_COM_ID,
        p_empid             => :USER_ID,
        p_req_category      => :P486_REQ_CATEGORY,
        p_req_date          => :P486_REQ_DATE,
        p_in_time           => :P486_IN_TIME,
        p_out_time          => :P486_OUT_TIME,
        p_reason            => :P486_REASON_PURPOSE,
        p_estimated_expense => :P486_ESTIMATED_EXPENSE
    );
END;
