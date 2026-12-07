-- ============================================================================
-- Page 486: Server-side Validation for Monthly Quota (Max 3 Allowed) & Time Check
-- Page Designer -> Validations -> Create Validation
-- Validation Name: VAL_SHORT_LEAVE_MONTHLY_LIMIT
-- Type: PL/SQL Function Returning Error Text
-- Associated Item: P486_REQ_DATE
-- Server-side Condition: Request IN ('CREATE', 'APPLY', 'SAVE', 'SUBMIT', 'FORWARD')
-- ============================================================================
DECLARE
    l_used       NUMBER;
    l_date       DATE;
    l_out_time   DATE;
    l_in_time    DATE;
    l_month_name VARCHAR2(50);

    FUNCTION parse_time(p_dt DATE, p_time_str VARCHAR2) RETURN DATE IS
        l_dt_str   VARCHAR2(20) := TO_CHAR(p_dt, 'YYYY-MM-DD');
        l_combined VARCHAR2(100);
    BEGIN
        IF TRIM(p_time_str) IS NULL THEN RETURN NULL; END IF;
        l_combined := l_dt_str || ' ' || TRIM(p_time_str);
        BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH12:MI AM'); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(l_combined, 'YYYY-MM-DD HH24:MI'); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(p_time_str, 'DD-MON-YYYY HH12:MI AM'); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(p_time_str, 'DD-MON-YYYY HH24:MI'); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(p_time_str, 'YYYY-MM-DD HH12:MI AM'); EXCEPTION WHEN OTHERS THEN NULL; END;
        BEGIN RETURN TO_DATE(p_time_str, 'YYYY-MM-DD HH24:MI'); EXCEPTION WHEN OTHERS THEN NULL; END;
        RETURN NULL;
    END;
BEGIN
    IF TRIM(:P486_REQ_DATE) IS NULL THEN
        RETURN 'আবেদনের তারিখ প্রদান করুন।';
    END IF;

    -- Date parsing
    BEGIN
        l_date := TO_DATE(:P486_REQ_DATE, 'YYYY-MM-DD');
    EXCEPTION WHEN OTHERS THEN
        BEGIN
            l_date := TO_DATE(:P486_REQ_DATE, 'DD-MON-YYYY');
        EXCEPTION WHEN OTHERS THEN
            l_date := TO_DATE(:P486_REQ_DATE);
        END;
    END;

    -- Policy Check: 3-per-month quota strictly applies to SHORT_LEAVE only
    -- across ALL conditions (Personal & Official, Late In / Mid-Day / Early Out)
    -- for the calendar month of the selected P486_REQ_DATE.
    -- SHORT_TOUR is exempt from the 3-day monthly limit.
    IF :P486_REQ_CATEGORY = 'SHORT_LEAVE' THEN
        l_used := HRMS.fn_get_monthly_sl_count(
            p_empid        => :USER_ID,
            p_req_date     => l_date,
            p_req_category => 'SHORT_LEAVE',
            p_purpose_type => NULL,
            p_exclude_id   => :P486_ID
        );

        IF l_used >= 3 THEN
            l_month_name := TO_CHAR(l_date, 'FMMonth YYYY');
            RETURN 'মাসিক কোটা অতিক্রম করেছে! প্রতি মাসে সর্বোচ্চ ৩টি শর্ট লিভ অনুমোদিত। ' || 
                   l_month_name || ' মাসে আপনি ইতোমধ্যে ' || l_used || 'টি শর্ট লিভ নিয়েছেন/আবেদন করেছেন।';
        END IF;
    END IF;

    -- Time format & sequence check (parsed as DATE so AM/PM & 10:00/11:00/01:00 PM compare accurately)
    IF TRIM(:P486_OUT_TIME) IS NULL OR TRIM(:P486_IN_TIME) IS NULL THEN
        RETURN 'শুরুর সময় (From Time) এবং শেষ সময় (To Time) উভয়ই প্রদান করুন।';
    END IF;

    l_out_time := parse_time(l_date, :P486_OUT_TIME);
    l_in_time  := parse_time(l_date, :P486_IN_TIME);

    IF l_out_time IS NULL OR l_in_time IS NULL THEN
        RETURN 'সময়ের ফরম্যাট সঠিক নয়। উদাহরণ: 08:00 AM এবং 10:30 AM (অথবা 24-hour ফরম্যাট 08:00, 10:30)।';
    END IF;

    IF l_in_time <= l_out_time THEN
        RETURN 'শেষ সময় (To Time) অবশ্যই শুরুর সময় (From Time) থেকে বেশি হতে হবে।';
    END IF;

    RETURN NULL;
END;
