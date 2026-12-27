/* Formatted on 10/4/2026 8:55:15 AM (QP5 v5.362) */
CREATE OR REPLACE FORCE VIEW V_LEAVE_APPROVAL
AS
    WITH resolved_steps AS (
        SELECT ma.leave_id,
               ma.EMPID,
               v.ipi AS empcode,
               v.FULLNAME,
               v.DEPARTMENT,
               v.DESIGNATION,
               ma.LEAVE_PURPOSE,
               ma.L_START_DATE,
               ma.L_END_DATE,
               ma.LEAVE_STATUS,
               mh.id AS did,
               mh.APPROVER_LEVEL,
               mh.APPROVER_ID,
               ap.IPI,
               mh.APPROVAL_DATE,
               mh.APPROVAL_STATUS,
               mh.COMMENTS,
               ma.REQUEST_STATUS,
               CASE ma.REQUEST_STATUS
                   WHEN 'D' THEN 'Draft'
                   WHEN 'F' THEN 'Forwarded'
                   WHEN 'A' THEN 'Final'
               END AS REQUEST_STATUS_TEXT,
               mh.com_id,
               mh.step_no,
               CASE mh.approver_level
                   WHEN 'RP' THEN 'Reporting Person'
                   WHEN 'HOD' THEN 'Head of Department'
                   WHEN 'PLANT_HEAD' THEN 'Plant Head'
                   WHEN 'MANAGING_DIRECTOR' THEN 'Managing Director'
                   WHEN 'LEAVE_RECORD' THEN 'HRD Record Keeping'
                   ELSE mh.approver_level
               END AS approver_level_text,
               ma.LEAVE_TYPE,
               ma.PROPOSED_DAYS,
               ma.APP_LEAVE_TYP,
               COALESCE(
                   lc.leave_type_id,
                   CASE WHEN REGEXP_LIKE(TRIM(ma.leave_type), '^[0-9]+$')
                        THEN TO_NUMBER(TRIM(ma.leave_type)) END,
                   (SELECT MAX(lt2.lt_id) KEEP (
                               DENSE_RANK FIRST ORDER BY
                                   CASE WHEN lt2.com_id = mh.com_id THEN 0 ELSE 1 END,
                                   CASE WHEN lt2.active_flag = 'Y' THEN 0 ELSE 1 END,
                                   lt2.lt_id
                           )
                      FROM LEAVE_TYPES lt2
                     WHERE UPPER(TRIM(lt2.short_code)) = UPPER(TRIM(ma.leave_type))
                       AND (lt2.com_id = mh.com_id OR lt2.com_id IS NULL))
               ) AS resolved_lt_id
          FROM LEAVE_REQUEST ma
          JOIN v_leave_approval_steps mh ON ma.leave_id = mh.leave_id
          JOIN v_emp v ON v.EMP_ID = ma.EMPID
          JOIN v_emp ap ON mh.APPROVER_ID = ap.EMP_ID
          LEFT JOIN LEAVE_CONSUMPTION lc ON lc.leave_id = ma.leave_id
    )
    SELECT r.leave_id,
           r.EMPID,
           r.empcode,
           r.FULLNAME,
           r.DEPARTMENT,
           r.DESIGNATION,
           r.LEAVE_PURPOSE,
           r.L_START_DATE,
           r.L_END_DATE,
           r.LEAVE_STATUS,
           r.did,
           r.APPROVER_LEVEL,
           r.APPROVER_ID,
           r.IPI,
           r.APPROVAL_DATE,
           r.APPROVAL_STATUS,
           r.COMMENTS,
           r.REQUEST_STATUS,
           r.REQUEST_STATUS_TEXT,
           r.com_id,
           r.step_no,
           r.approver_level_text,
           r.LEAVE_TYPE,
           r.PROPOSED_DAYS,
           r.APP_LEAVE_TYP,
           lt.LT_ID AS LEAVE_TYPE_ID,
           lt.SHORT_CODE AS LEAVE_TYPE_CODE,
           lt.LEAVE_TYPE_NAME
      FROM resolved_steps r
      LEFT JOIN LEAVE_TYPES lt ON lt.lt_id = r.resolved_lt_id;
