-- ============================================================================
-- Page 486: After Submit Process (Save / Update Draft & Submit to Workflow)
-- Processing -> Processing -> Add Process
-- Process Name: PROCESS_SHORT_LEAVE_FORM
-- Type: Execute Code (PL/SQL)
-- When Button Pressed: (leave blank)
-- Server-side Condition (PL/SQL Expression):
--   apex_application.g_request IN ('CREATE', 'APPLY', 'SAVE', 'SAVE_DRAFT', 'SUBMIT', 'FORWARD')
-- Behavior:
--   - SAVE_DRAFT / SAVE : Saves new draft or updates existing draft (keeps Draft status).
--   - CREATE / APPLY / SUBMIT / FORWARD : Saves/updates draft AND submits to approval workflow.
-- ============================================================================
DECLARE
    l_original_id       NUMBER := CASE WHEN TRIM(:P486_ID) IS NOT NULL THEN TO_NUMBER(TRIM(:P486_ID)) END;
    l_id                NUMBER := l_original_id;
    l_req_date          DATE;
    l_out_time          DATE;
    l_in_time           DATE;
    l_req_category      VARCHAR2(20) := NVL(TRIM(:P486_REQ_CATEGORY), 'SHORT_LEAVE');
    l_destination       VARCHAR2(250);
    l_transport_mode    VARCHAR2(50);
    l_is_expense_claim  VARCHAR2(1);
    l_estimated_expense NUMBER := 0;

    FUNCTION parse_date(p_dt_str VARCHAR2) RETURN DATE IS
        l_raw VARCHAR2(100) := TRIM(p_dt_str);
    BEGIN
        IF l_raw IS NULL THEN RETURN NULL; END IF;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'YYYY-MM-DD'));  EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-YYYY')); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-RRRR')); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD/MM/YYYY'));  EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MM-YYYY'));  EXCEPTION WHEN OTHERS THEN NULL; END;
        RETURN TRUNC(TO_DATE(l_raw));
    END;

    FUNCTION parse_time(p_dt DATE, p_time_str VARCHAR2) RETURN DATE IS
        l_dt_str   VARCHAR2(20)  := TO_CHAR(TRUNC(p_dt), 'YYYY-MM-DD');
        l_raw      VARCHAR2(100) := TRIM(p_time_str);
        l_combined VARCHAR2(130);
        l_parsed   DATE;
    BEGIN
        IF p_dt IS NULL OR l_raw IS NULL THEN RETURN NULL; END IF;

        l_combined := l_dt_str || ' ' || l_raw;
        BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH12:MI AM');    EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH12:MI:SS AM'); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH24:MI');       EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH24:MI:SS');    EXCEPTION WHEN OTHERS THEN NULL; END;

        -- Handle full date-time strings and re-anchor time-of-day onto TRUNC(p_dt)
        BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH12:MI AM');    EXCEPTION WHEN OTHERS THEN NULL; END;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH12:MI:SS AM'); EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH24:MI');       EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'YYYY-MM-DD HH24:MI:SS');    EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-YYYY HH12:MI AM');   EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-YYYY HH12:MI:SS AM');EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-YYYY HH24:MI');      EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-RRRR HH12:MI AM');   EXCEPTION WHEN OTHERS THEN NULL; END; END IF;
        IF l_parsed IS NULL THEN BEGIN l_parsed := TO_DATE(l_raw, 'DD-MON-RRRR HH24:MI');      EXCEPTION WHEN OTHERS THEN NULL; END; END IF;

        IF l_parsed IS NOT NULL THEN
            RETURN TRUNC(p_dt) + (l_parsed - TRUNC(l_parsed));
        END IF;

        RAISE_APPLICATION_ERROR(-20853, 'Invalid time format. Use e.g. 08:00 AM or 14:30.');
    END;
BEGIN
    -- Parse Date and Times (IN_TIME = Start Time, OUT_TIME = End Time; anchored onto l_req_date)
    l_req_date := parse_date(:P486_REQ_DATE);
    l_in_time  := parse_time(l_req_date, :P486_IN_TIME);
    l_out_time := parse_time(l_req_date, :P486_OUT_TIME);

    -- Clean Tour-only fields if category is SHORT_LEAVE; safely strip commas from formatted expense
    IF l_req_category = 'SHORT_TOUR' THEN
        l_destination      := TRIM(:P486_DESTINATION_PLACE);
        l_transport_mode   := TRIM(:P486_TRANSPORT_MODE);
        l_is_expense_claim := NVL(TRIM(:P486_IS_EXPENSE_CLAIM), 'N');
        IF TRIM(:P486_ESTIMATED_EXPENSE) IS NOT NULL THEN
            l_estimated_expense := TO_NUMBER(REPLACE(TRIM(:P486_ESTIMATED_EXPENSE), ',', ''));
        ELSE
            l_estimated_expense := 0;
        END IF;
    ELSE
        l_destination       := NULL;
        l_transport_mode    := NULL;
        l_is_expense_claim  := 'N';
        l_estimated_expense := 0;
    END IF;

    SAVEPOINT sp_save_short_leave;

    -- 1. Save new Draft or Update existing Draft in Database
    HRMS.pkg_short_leave_approval.save_draft(
        p_id                => l_id,
        p_company_id        => :G_COM_ID,
        p_actor_id          => :USER_ID,
        p_empid             => :USER_ID,
        p_req_category      => l_req_category,
        p_purpose_type      => NVL(TRIM(:P486_PURPOSE_TYPE), 'PERSONAL'),
        p_req_date          => l_req_date,
        p_out_time          => l_out_time,
        p_in_time           => l_in_time,
        p_reason            => TRIM(:P486_REASON_PURPOSE),
        p_destination       => l_destination,
        p_contact           => TRIM(:P486_CONTACT_DURING_ABS),
        p_transport_mode    => l_transport_mode,
        p_is_expense_claim  => l_is_expense_claim,
        p_estimated_expense => l_estimated_expense,
        p_comments          => NULL,
        p_sl_mode           => NVL(TRIM(:P486_SL_MODE), 'MID_DAY')
    );

    -- 2. If user pressed Apply/Submit/Forward/Create, route to Supervisor RP/HOD
    IF :REQUEST IN ('CREATE', 'APPLY', 'SUBMIT', 'FORWARD') THEN
        HRMS.pkg_short_leave_approval.submit_request(
            p_id         => l_id,
            p_company_id => :G_COM_ID,
            p_actor_id   => :USER_ID
        );
    END IF;

    :P486_ID := l_id;

EXCEPTION WHEN OTHERS THEN
    ROLLBACK TO sp_save_short_leave;
    :P486_ID := l_original_id;
    RAISE;
END;
