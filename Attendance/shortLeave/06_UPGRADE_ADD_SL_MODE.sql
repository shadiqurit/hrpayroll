-- ============================================================================
-- SHORT LEAVE & SHORT TOUR MODULE
-- 06_UPGRADE_ADD_SL_MODE.sql
-- Run this ONLY if SHORT_LEAVE_TOUR_REQ was already created without SL_MODE.
-- Supports: LATE_IN (সকালে দেরিতে আসা), MID_DAY (অফিস চলাকালীন), EARLY_OUT (আগে প্রস্থান)
-- ============================================================================

DECLARE
    l_cnt NUMBER;
BEGIN
    SELECT COUNT(*)
      INTO l_cnt
      FROM all_tab_columns
     WHERE owner = 'HRMS'
       AND table_name = 'SHORT_LEAVE_TOUR_REQ'
       AND column_name = 'SL_MODE';

    IF l_cnt = 0 THEN
        EXECUTE IMMEDIATE '
            ALTER TABLE HRMS.SHORT_LEAVE_TOUR_REQ
            ADD (SL_MODE VARCHAR2(20 BYTE) DEFAULT ''MID_DAY'' NOT NULL)
        ';
        EXECUTE IMMEDIATE '
            ALTER TABLE HRMS.SHORT_LEAVE_TOUR_REQ
            ADD (CONSTRAINT CK_SL_MODE CHECK (SL_MODE IN (''LATE_IN'', ''MID_DAY'', ''EARLY_OUT'')))
        ';
        EXECUTE IMMEDIATE '
            COMMENT ON COLUMN HRMS.SHORT_LEAVE_TOUR_REQ.SL_MODE IS
            ''LATE_IN (morning late arrival from office start to in-time), MID_DAY (during office hours), EARLY_OUT (leaving before shift end)''
        ';
    END IF;
END;
/
