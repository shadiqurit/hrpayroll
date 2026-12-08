-- ============================================================================
-- Page 486: After Submit Process (Delete Draft)
-- Processing -> Processing -> Add Process
-- Process Name: DELETE_SHORT_LEAVE_DRAFT
-- Type: Execute Code (PL/SQL)
-- When Button Pressed: DELETE_DRAFT (Execute Validations = No on the button)
-- Server-side Condition: Request = 'DELETE_DRAFT' (and P486_ID IS NOT NULL)
-- ============================================================================
DECLARE
    l_id NUMBER;
BEGIN
    IF TRIM(:P486_ID) IS NULL THEN
        RAISE_APPLICATION_ERROR(-20862, 'No draft selected to delete.');
    END IF;

    l_id := TO_NUMBER(TRIM(:P486_ID));

    HRMS.pkg_short_leave_approval.delete_draft(
        p_id       => l_id,
        p_actor_id => :USER_ID
    );

    :P486_ID := NULL;
END;
