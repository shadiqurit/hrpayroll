-- ============================================================================
-- Page 486: Server-side Validation for Edit Eligibility, Monthly Quota (Max 3),
--           Date/Time, Reason, and Expense Check
-- Page Designer -> Validations -> Create Validation
-- Validation Name: VAL_SHORT_LEAVE_MONTHLY_LIMIT
-- Type: PL/SQL Function Returning Error Text
-- Associated Item: P486_REQ_DATE
-- Server-side Condition (PL/SQL Expression):
--   apex_application.g_request IN ('CREATE', 'APPLY', 'SAVE', 'SAVE_DRAFT', 'SUBMIT', 'FORWARD')
-- ============================================================================
DECLARE
    l_id         NUMBER;
    l_used       NUMBER;
    l_draft_cnt  NUMBER;
    l_date       DATE;
    l_out_time   DATE;
    l_in_time    DATE;
    l_expense    NUMBER;
    l_month_name VARCHAR2(50);

    FUNCTION parse_date(p_dt_str VARCHAR2) RETURN DATE IS
        l_raw VARCHAR2(100) := TRIM(p_dt_str);
    BEGIN
        IF l_raw IS NULL THEN RETURN NULL; END IF;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'YYYY-MM-DD'));  EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-YYYY')); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MON-RRRR')); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD/MM/YYYY'));  EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw, 'DD-MM-YYYY'));  EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TRUNC(TO_DATE(l_raw));                EXCEPTION WHEN OTHERS THEN NULL; END;
        RETURN NULL;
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

        RETURN NULL;
    END;
BEGIN
    -- 1. If editing an existing record, confirm it belongs to the user and is still Draft
    IF TRIM(:P486_ID) IS NOT NULL THEN
        BEGIN
            l_id := TO_NUMBER(TRIM(:P486_ID));
        EXCEPTION WHEN OTHERS THEN
            RETURN 'অবৈধ আবেদন আইডি (Invalid Request ID)।';
        END;

        SELECT COUNT(*)
          INTO l_draft_cnt
          FROM HRMS.short_leave_tour_req r
         WHERE r.id = l_id
           AND r.empid = :USER_ID
           AND (:G_COM_ID IS NULL OR r.com_id = :G_COM_ID)
           AND r.status = 'D'
           AND r.request_status = 'D';

        IF l_draft_cnt = 0 THEN
            RETURN 'শুধুমাত্র নিজের ড্রাফট (Draft) আবেদন এডিট করা যাবে। জমা দেওয়া বা অনুমোদিত আবেদন পরিবর্তন করা যাবে না।';
        END IF;
    END IF;

    -- 2. Date validation
    IF TRIM(:P486_REQ_DATE) IS NULL THEN
        RETURN 'আবেদনের তারিখ প্রদান করুন।';
    END IF;

    l_date := parse_date(:P486_REQ_DATE);
    IF l_date IS NULL THEN
        RETURN 'তারিখের ফরম্যাট সঠিক নয় (সঠিক ফরম্যাট: YYYY-MM-DD)।';
    END IF;

    -- 3. Policy Check: 3-per-month quota strictly applies to SHORT_LEAVE only
    --    across ALL conditions (Personal & Official, Late In / Mid-Day / Early Out)
    --    for the calendar month of the selected P486_REQ_DATE.
    --    SHORT_TOUR is exempt from the 3-day monthly limit.
    IF :P486_REQ_CATEGORY = 'SHORT_LEAVE' THEN
        l_used := HRMS.fn_get_monthly_sl_count(
            p_empid        => :USER_ID,
            p_req_date     => l_date,
            p_req_category => 'SHORT_LEAVE',
            p_purpose_type => NULL,
            p_exclude_id   => l_id
        );

        IF l_used >= 3 THEN
            l_month_name := TO_CHAR(l_date, 'FMMonth YYYY');
            RETURN 'মাসিক কোটা অতিক্রম করেছে! প্রতি মাসে সর্বোচ্চ ৩টি শর্ট লিভ অনুমোদিত। ' ||
                   l_month_name || ' মাসে আপনি ইতোমধ্যে ' || l_used || 'টি শর্ট লিভ নিয়েছেন/আবেদন করেছেন।';
        END IF;
    END IF;

    -- 4. Time format & sequence check (IN_TIME = Start Time, OUT_TIME = End Time)
    IF TRIM(:P486_IN_TIME) IS NULL OR TRIM(:P486_OUT_TIME) IS NULL THEN
        RETURN 'শুরুর সময় (In Time / Start Time) এবং শেষ সময় (Out Time / End Time) উভয়ই প্রদান করুন।';
    END IF;

    l_in_time  := parse_time(l_date, :P486_IN_TIME);
    l_out_time := parse_time(l_date, :P486_OUT_TIME);

    IF l_in_time IS NULL OR l_out_time IS NULL THEN
        RETURN 'সময়ের ফরম্যাট সঠিক নয়। উদাহরণ: 08:00 AM এবং 10:30 AM (অথবা 24-hour ফরম্যাট 08:00, 10:30)।';
    END IF;

    IF l_out_time <= l_in_time THEN
        RETURN 'শেষ সময় (Out Time / End Time) অবশ্যই শুরুর সময় (In Time / Start Time) থেকে বেশি হতে হবে।';
    END IF;

    -- 5. Reason required check
    IF TRIM(:P486_REASON_PURPOSE) IS NULL THEN
        RETURN 'কারণ / বিবরণ (Reason) অবশ্যই প্রদান করুন।';
    END IF;

    -- 6. Estimated expense numeric check (supports comma-formatted values like 1,500.00)
    IF :P486_REQ_CATEGORY = 'SHORT_TOUR' AND TRIM(:P486_ESTIMATED_EXPENSE) IS NOT NULL THEN
        BEGIN
            l_expense := TO_NUMBER(REPLACE(TRIM(:P486_ESTIMATED_EXPENSE), ',', ''));
            IF l_expense < 0 THEN
                RETURN 'আনুমানিক খরচ ঋণাত্মক হতে পারবে না।';
            END IF;
        EXCEPTION WHEN OTHERS THEN
            RETURN 'আনুমানিক খরচের মান সঠিক সংখ্যা নয়।';
        END;
    END IF;

    RETURN NULL;
END;
