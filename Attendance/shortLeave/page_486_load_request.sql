-- ============================================================================
-- Page 486: Pre-Rendering -> Before Header Process (Load Existing Request / Init Form)
-- Process Name: LOAD_SHORT_LEAVE_FORM
-- Point: Before Header
-- Type: Execute Code (PL/SQL)
-- Purpose:
--   1. When P486_ID is passed (Edit Draft / View Request), loads all Page 486
--      items in exact UI format (REQ_DATE as YYYY-MM-DD, IN_TIME [Start Time]
--      and OUT_TIME [End Time] as HH12:MI AM) and verifies ownership.
--   2. Sets P486_READONLY authoritatively from DB status ('N' only for Drafts,
--      'Y' for Pending / Approved / Rejected / Cancelled).
--   3. Preserves user's unsaved edits if Page 486 reloads after a validation error.
--   4. Initializes defaults cleanly for a new request (P486_ID IS NULL).
-- ============================================================================
DECLARE
    l_id  NUMBER;
    l_rec HRMS.short_leave_tour_req%ROWTYPE;
BEGIN
    -- Do not overwrite unsaved user edits when Page 486 re-renders after a validation error
    IF APEX_ERROR.HAVE_ERRORS_OCCURRED THEN
        RETURN;
    END IF;

    IF TRIM(:P486_ID) IS NOT NULL THEN
        BEGIN
            l_id := TO_NUMBER(TRIM(:P486_ID));
        EXCEPTION WHEN OTHERS THEN
            RAISE_APPLICATION_ERROR(-20864, 'Invalid Short Leave / Tour Request ID.');
        END;

        BEGIN
            SELECT r.*
              INTO l_rec
              FROM HRMS.short_leave_tour_req r
             WHERE r.id = l_id
               AND r.empid = :USER_ID
               AND (:G_COM_ID IS NULL OR r.com_id = :G_COM_ID);
        EXCEPTION WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20858, 'Short leave / tour request not found or access denied.');
        END;

        :P486_ID                 := l_rec.id;
        :P486_EMPID              := l_rec.empid;
        :P486_REQ_CATEGORY       := l_rec.req_category;
        :P486_PURPOSE_TYPE       := l_rec.purpose_type;
        :P486_SL_MODE            := NVL(l_rec.sl_mode, 'MID_DAY');
        :P486_REQ_DATE           := TO_CHAR(l_rec.req_date, 'YYYY-MM-DD');
        :P486_IN_TIME            := TO_CHAR(l_rec.in_time, 'HH12:MI AM');   -- Start Time
        :P486_OUT_TIME           := TO_CHAR(l_rec.out_time, 'HH12:MI AM');  -- End Time
        :P486_DURATION           := l_rec.duration_display;
        :P486_REASON_PURPOSE     := l_rec.reason_purpose;
        :P486_DESTINATION_PLACE  := l_rec.destination_place;
        :P486_TRANSPORT_MODE     := l_rec.transport_mode;
        :P486_IS_EXPENSE_CLAIM   := NVL(l_rec.is_expense_claim, 'N');
        :P486_ESTIMATED_EXPENSE  := l_rec.estimated_expense;
        :P486_CONTACT_DURING_ABS := l_rec.contact_during_abs;

        -- Only applicant's own Draft requests are editable; all other views are strictly Read-Only
        IF l_rec.empid = :USER_ID AND l_rec.status = 'D' AND l_rec.request_status = 'D' THEN
            :P486_READONLY := 'N';
        ELSE
            :P486_READONLY := 'Y';
        END IF;
    ELSE
        -- New request defaults
        :P486_EMPID            := :USER_ID;
        :P486_READONLY         := 'N';
        :P486_REQ_CATEGORY     := NVL(TRIM(:P486_REQ_CATEGORY), 'SHORT_LEAVE');
        :P486_PURPOSE_TYPE     := NVL(TRIM(:P486_PURPOSE_TYPE), 'PERSONAL');
        :P486_SL_MODE          := NVL(TRIM(:P486_SL_MODE), 'MID_DAY');
        :P486_REQ_DATE         := NVL(TRIM(:P486_REQ_DATE), TO_CHAR(SYSDATE, 'YYYY-MM-DD'));
        :P486_IS_EXPENSE_CLAIM := NVL(TRIM(:P486_IS_EXPENSE_CLAIM), 'N');
    END IF;
END;
