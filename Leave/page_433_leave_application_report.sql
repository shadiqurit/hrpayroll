-- Oracle APEX Page 433 - Leave Application Details Report (PL/SQL Dynamic Content)
-- Items: :P433_LEAVE_ID (required), :P433_APPDATE (optional), :G_COM_ID (optional)
DECLARE
    l_leave_id        NUMBER;
    l_req_found       BOOLEAN := FALSE;
    l_emp_id          NUMBER;
    l_emp_com_id      NUMBER;
    l_com_id          NUMBER;
    l_com_name        VARCHAR2(200);
    l_com_addr        VARCHAR2(300);
    l_ipi             VARCHAR2(200);
    l_fullname        VARCHAR2(200);
    l_desig           VARCHAR2(300);
    l_dept            VARCHAR2(300);
    l_join_date       DATE;
    l_jobloc          VARCHAR2(300);
    l_app_leave_type  VARCHAR2(30);
    l_app_type_change VARCHAR2(30);
    l_app_lt_id       NUMBER;
    l_app_short_code  VARCHAR2(30);
    l_app_type_name   VARCHAR2(100);
    l_app_applied_dt  DATE;
    l_app_start_date  DATE;
    l_app_end_date    DATE;
    l_app_days        NUMBER := 0;
    l_app_status      VARCHAR2(10);
    l_app_status_txt  VARCHAR2(30);
    l_app_purpose     VARCHAR2(500);
    l_app_contact     VARCHAR2(500);
    l_app_upd_date    DATE;
    l_app_year        NUMBER;
    l_app_dt_disp     VARCHAR2(100);
    l_self_cons_id    NUMBER;
    l_self_cons_date  DATE;
    l_self_consum_yr  NUMBER;
    l_self_cons_days  NUMBER;
    l_self_cons_lt_id NUMBER;
    l_ref_cutoff_date DATE;
    l_app_start_yyyymm NUMBER;
    l_bal_cnt         PLS_INTEGER := 0;
    l_act_cnt         PLS_INTEGER := 0;
    l_approved_by     VARCHAR2(500);

    FUNCTION fmt_days (p_val IN NUMBER) RETURN VARCHAR2 IS
        l_n NUMBER := ROUND(NVL(p_val, 0), 2);
    BEGIN
        IF l_n = TRUNC(l_n) THEN RETURN TO_CHAR(l_n, 'FM999999990'); END IF;
        RETURN RTRIM(TO_CHAR(l_n, 'FM999999990.99'), '0');
    END;

    FUNCTION esc (p_val IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN HTF.ESCAPE_SC(NVL(p_val, ''));
    END;
BEGIN
    sys.htp.p('<div id="divToPrint">
<style>
.p433{max-width:820px;margin:0 auto;padding:12px 16px;background:#fff;color:#000;font-family:Arial,Helvetica,sans-serif;font-size:13px;line-height:1.45;box-sizing:border-box}
.p433 .hdr{text-align:center;margin-bottom:14px}
.p433 .hdr h1{margin:0 0 4px;font-size:20px;font-weight:700;color:#000}
.p433 .hdr p{margin:2px 0;font-size:12px;color:#000}
.p433 .hdr h2{margin:8px 0 0;font-size:17px;font-weight:700;text-decoration:underline;color:#000}
.p433 .top-row{display:flex;justify-content:space-between;align-items:flex-start;gap:16px;margin-bottom:14px}
.p433 .to-box p{margin:2px 0}
.p433 .app-box{border:1px solid #000 !important;padding:6px 12px;font-size:12.5px;white-space:nowrap}
.p433 .app-box p{margin:2px 0}
.p433 table.info-tbl{width:100%;border-collapse:collapse;border:0 !important;margin:0 0 14px}
.p433 table.info-tbl td{border:0 !important;padding:2px 4px 2px 0;text-align:left;vertical-align:top;font-size:13px}
.p433 table.info-tbl td.lbl{width:165px;font-weight:700;white-space:nowrap}
.p433 h3{margin:16px 0 6px;font-size:15px;font-weight:700;color:#000}
.p433 table.rep-tbl{width:100%;border-collapse:collapse !important;border-spacing:0 !important;margin:0 0 8px;border:1px solid #000 !important}
.p433 table.rep-tbl th,.p433 table.rep-tbl td{border:1px solid #000 !important;padding:6px 8px;text-align:center;vertical-align:middle;font-size:12.5px}
.p433 table.rep-tbl th{background:#f2f2f2 !important;font-weight:700;color:#000}
.p433 table.rep-tbl td.tl{text-align:left}
.p433 table.rep-tbl tr.cur td{font-weight:700;background:#f3f7ff !important}
.p433 table.rep-tbl td.neg{color:#b00020;font-weight:700}
.p433 .note{font-size:11.5px;color:#444;font-style:italic;margin:2px 0 12px}
.p433 .empty-cell{color:#555;font-style:italic}
.p433 .empty-state{text-align:center;padding:20px;color:#555;border:1px dashed #999;margin-top:10px}
.p433 .approved{margin-top:22px;font-size:13px}
@media print{
  @page{size:A4 portrait;margin:10mm}
  html,body{margin:0;padding:0;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p433{width:100%;max-width:none;margin:0;padding:0;font-size:11.5px}
  .p433 .hdr h1{font-size:17px}
  .p433 .hdr p{font-size:11px}
  .p433 .hdr h2{font-size:14px}
  .p433 .app-box{border:1px solid #000 !important;font-size:11px;padding:5px 10px}
  .p433 table.info-tbl td{font-size:11.5px;border:0 !important}
  .p433 h3{font-size:13px;margin:14px 0 5px}
  .p433 table.rep-tbl{width:100% !important;border-collapse:collapse !important;border:1px solid #000 !important}
  .p433 table.rep-tbl th,.p433 table.rep-tbl td{border:1px solid #000 !important;padding:4px 6px;font-size:11px;-webkit-print-color-adjust:exact;print-color-adjust:exact}
  .p433 table.rep-tbl th{background:#f2f2f2 !important}
  .p433 table.rep-tbl tr.cur td{background:#f3f7ff !important}
  .p433 thead{display:table-header-group}
  .p433 tr{page-break-inside:avoid;break-inside:avoid}
}
</style>
<div class="p433">');

    IF :P433_LEAVE_ID IS NULL OR NOT REGEXP_LIKE(TRIM(:P433_LEAVE_ID), '^[0-9]+$') THEN
        sys.htp.p('<div class="empty-state">Please select a valid Leave Application ID to view this report.</div></div></div>');
        RETURN;
    END IF;
    l_leave_id := TO_NUMBER(TRIM(:P433_LEAVE_ID));

    FOR r IN (
        SELECT lr.empid, e.com_id AS emp_com_id,
               NVL(v.ipi, e.emp_id) AS ipi,
               NVL(v.fullname, TRIM(e.f_name || ' ' || e.l_name)) AS fullname,
               v.designation, v.department,
               NVL(e.join_date, v.join_date) AS join_date, v.jobloc,
               TRIM(lr.leave_type) AS raw_leave_type,
               TRIM(lr.app_leave_typ) AS app_leave_typ,
               NVL(lr.applied_date, lr.ent_date) AS applied_date,
               TRUNC(lr.l_start_date) AS l_start_date,
               TRUNC(lr.l_end_date) AS l_end_date,
               NVL(lr.proposed_days, 0) AS proposed_days,
               UPPER(TRIM(NVL(lr.leave_status, 'P'))) AS leave_status,
               lr.leave_purpose, lr.leave_address, lr.upd_date
          FROM leave_request lr
          LEFT JOIN v_emp v ON v.emp_id = lr.empid
          LEFT JOIN employees e ON e.id = lr.empid
         WHERE lr.leave_id = l_leave_id
    ) LOOP
        l_req_found      := TRUE;
        l_emp_id         := r.empid;
        l_emp_com_id     := r.emp_com_id;
        l_ipi            := r.ipi;
        l_fullname       := r.fullname;
        l_desig          := r.designation;
        l_dept           := r.department;
        l_join_date      := r.join_date;
        l_jobloc         := r.jobloc;
        l_app_leave_type := r.raw_leave_type;
        l_app_type_change := r.app_leave_typ;
        l_app_applied_dt := r.applied_date;
        l_app_start_date := r.l_start_date;
        l_app_end_date   := r.l_end_date;
        l_app_days       := r.proposed_days;
        l_app_status     := r.leave_status;
        l_app_purpose    := r.leave_purpose;
        l_app_contact    := r.leave_address;
        l_app_upd_date   := r.upd_date;
    END LOOP;

    IF NOT l_req_found THEN
        sys.htp.p('<div class="empty-state">No leave application found for Application ID ' || l_leave_id || '.</div></div></div>');
        RETURN;
    END IF;

    l_app_status_txt := CASE l_app_status
        WHEN 'D' THEN 'Draft' WHEN 'P' THEN 'Pending' WHEN 'F' THEN 'Forwarded'
        WHEN 'A' THEN 'Approved' WHEN 'R' THEN 'Rejected' ELSE l_app_status END;

    l_com_id := CASE WHEN :G_COM_ID IS NOT NULL AND REGEXP_LIKE(TRIM(:G_COM_ID), '^[0-9]+$')
                     THEN TO_NUMBER(TRIM(:G_COM_ID)) ELSE l_emp_com_id END;
    BEGIN
        SELECT name, address INTO l_com_name, l_com_addr FROM company WHERE id = l_com_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN NULL;
    END;

    BEGIN
        SELECT lc.consumption_id, TRUNC(NVL(lc.consumption_date, lc.ent_date)),
               lc.consum_year, lc.consumed_days, lc.leave_type_id
          INTO l_self_cons_id, l_self_cons_date, l_self_consum_yr, l_self_cons_days, l_self_cons_lt_id
          FROM leave_consumption lc
         WHERE lc.leave_id = l_leave_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN l_self_cons_id := NULL;
    END;

    IF l_self_cons_lt_id IS NOT NULL THEN
        BEGIN
            SELECT lt.lt_id, UPPER(TRIM(lt.short_code)), lt.leave_type_name
              INTO l_app_lt_id, l_app_short_code, l_app_type_name
              FROM leave_types lt WHERE lt.lt_id = l_self_cons_lt_id;
        EXCEPTION WHEN NO_DATA_FOUND THEN l_app_lt_id := l_self_cons_lt_id;
        END;
    ELSIF REGEXP_LIKE(NVL(l_app_leave_type, ''), '^[0-9]+$') THEN
        BEGIN
            SELECT lt.lt_id, UPPER(TRIM(lt.short_code)), lt.leave_type_name
              INTO l_app_lt_id, l_app_short_code, l_app_type_name
              FROM leave_types lt WHERE lt.lt_id = TO_NUMBER(l_app_leave_type);
        EXCEPTION WHEN NO_DATA_FOUND THEN l_app_lt_id := TO_NUMBER(l_app_leave_type);
        END;
    ELSE
        FOR lt_r IN (
            SELECT lt.lt_id, UPPER(TRIM(lt.short_code)) AS short_code, lt.leave_type_name
              FROM leave_types lt
             WHERE UPPER(TRIM(lt.short_code)) = UPPER(TRIM(l_app_leave_type))
               AND (lt.com_id = l_emp_com_id OR lt.com_id IS NULL)
             ORDER BY CASE WHEN lt.com_id = l_emp_com_id THEN 0 ELSE 1 END,
                      CASE WHEN lt.active_flag = 'Y' THEN 0 ELSE 1 END, lt.lt_id
        ) LOOP
            l_app_lt_id := lt_r.lt_id; l_app_short_code := lt_r.short_code; l_app_type_name := lt_r.leave_type_name;
            EXIT;
        END LOOP;
    END IF;

    IF l_app_short_code IS NULL THEN
        l_app_short_code := UPPER(TRIM(NVL(l_app_leave_type, 'ID_' || NVL(TO_CHAR(l_app_lt_id), 'UNKNOWN'))));
    END IF;
    IF l_app_type_name IS NULL THEN l_app_type_name := l_app_short_code; END IF;

    l_app_year := NVL(l_self_consum_yr, EXTRACT(YEAR FROM l_app_start_date));
    IF l_app_status = 'A' AND l_self_cons_days IS NOT NULL THEN l_app_days := l_self_cons_days; END IF;

    -- Legacy unlinked consumption matcher so approved pre-FK rows are never double-counted
    IF l_self_cons_id IS NULL AND l_app_status = 'A' THEN
        FOR u IN (
            SELECT lc.consumption_id,
                   TRUNC(NVL(lc.consumption_date, lc.ent_date)) AS cons_date
              FROM leave_consumption lc
              JOIN leave_types lt ON lt.lt_id = lc.leave_type_id
             WHERE lc.leave_id IS NULL
               AND lc.empid = l_emp_id
               AND UPPER(TRIM(NVL(lt.short_code, 'ID_' || TO_CHAR(lt.lt_id)))) = l_app_short_code
               AND NVL(lc.consum_year, EXTRACT(YEAR FROM NVL(lc.start_date, lc.consumption_date))) = l_app_year
               AND lc.consumed_days = l_app_days
               AND TRUNC(NVL(lc.start_date, lc.consumption_date)) = l_app_start_date
               AND (TRUNC(lc.end_date) = l_app_end_date
                    OR (lc.end_date IS NULL AND l_app_start_date = l_app_end_date))
             ORDER BY lc.consumption_id ASC
        ) LOOP
            l_self_cons_id := u.consumption_id; l_self_cons_date := u.cons_date; EXIT;
        END LOOP;
    END IF;

    SELECT MAX(TRUNC(h.approval_date)) INTO l_ref_cutoff_date
      FROM leave_app_history h
     WHERE h.leave_id = l_leave_id AND UPPER(TRIM(h.approval_status)) IN ('APPROVED', 'REJECTED');

    l_ref_cutoff_date := TRUNC(NVL(l_self_cons_date,
        NVL(l_ref_cutoff_date, NVL(l_app_upd_date, NVL(l_app_applied_dt, l_app_start_date)))));
    l_app_start_yyyymm := TO_NUMBER(TO_CHAR(l_app_start_date, 'YYYYMM'));
    l_app_dt_disp := NVL(TRIM(:P433_APPDATE),
        CASE WHEN l_app_applied_dt IS NOT NULL
             THEN TO_CHAR(l_app_applied_dt, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') ELSE '-' END);

    sys.htp.p('<div class="hdr">' ||
        CASE WHEN l_com_name IS NOT NULL THEN '<h1>' || esc(l_com_name) || '</h1>' END ||
        '<p>Form No. 06-16-HRD_F007, Rev 00, Rev date: 01-12-2017</p>' ||
        '<h2>Leave Application Form</h2></div>' ||
        '<div class="top-row">' ||
        '<div class="to-box"><p>The Management</p>' ||
        '<p>' || esc(NVL(l_com_name, 'The IBN SINA Pharmaceutical Industry PLC')) || '</p>' ||
        '<p>' || esc(NVL(TRIM(l_com_addr), '3, Asad Gate, Mirpur Road, Mohammadpur, Dhaka-1207')) || '</p></div>' ||
        '<div class="app-box"><p><strong>Application ID :</strong> ' || l_leave_id || '</p>' ||
        '<p><strong>Application Date :</strong> ' || esc(l_app_dt_disp) || '</p></div></div>' ||
        '<table class="info-tbl">' ||
        '<tr><td class="lbl">Applicant Staff No :</td><td>' || esc(NVL(l_ipi, '-')) || '</td></tr>' ||
        '<tr><td class="lbl">Applicant Name :</td><td>' || esc(NVL(l_fullname, '-')) || '</td></tr>' ||
        '<tr><td class="lbl">Designation :</td><td>' || esc(NVL(l_desig, '-')) || '</td></tr>' ||
        '<tr><td class="lbl">Department :</td><td>' || esc(NVL(l_dept, '-')) || '</td></tr>' ||
        '<tr><td class="lbl">Joining Date :</td><td>' ||
        CASE WHEN l_join_date IS NOT NULL
             THEN TO_CHAR(l_join_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') ELSE '-' END || '</td></tr>' ||
        '<tr><td class="lbl">Working Location :</td><td>' || esc(NVL(l_jobloc, '-')) || '</td></tr>' ||
        '<tr><td class="lbl">Applied for :</td><td>' ||
        esc(l_app_type_name) || ' &mdash; ' || fmt_days(l_app_days) ||
        CASE WHEN l_app_days = 1 THEN ' Day' ELSE ' Days' END ||
        CASE
            WHEN l_app_start_date IS NOT NULL AND l_app_end_date IS NOT NULL AND l_app_start_date = l_app_end_date
                THEN ' (' || TO_CHAR(l_app_start_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || ')'
            WHEN l_app_start_date IS NOT NULL AND l_app_end_date IS NOT NULL
                THEN ' (' || TO_CHAR(l_app_start_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || ' to ' ||
                     TO_CHAR(l_app_end_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') || ')'
            ELSE '' END || ' [' || esc(l_app_status_txt) || ']' ||
        CASE WHEN l_app_type_change IS NOT NULL
             THEN ' <span style="font-size:11.5px;color:#444">(HRD Type Change: ' || esc(l_app_type_change) || ')</span>'
             ELSE '' END || '</td></tr>' ||
        '<tr><td class="lbl">Purpose of Leave :</td><td>' || esc(NVL(l_app_purpose, '-')) || '</td></tr>' ||
        '<tr><td class="lbl">Contact Details :</td><td>' || esc(NVL(l_app_contact, '-')) || '</td></tr>' ||
        '</table>' ||
        '<h3>Leave Balance (' || l_app_year || '):</h3>' ||
        '<table class="rep-tbl" border="1" cellspacing="0" cellpadding="6" style="border-collapse:collapse;width:100%">' ||
        '<thead><tr><th>Type of Leave</th><th>Entitlement</th><th>Availed</th><th>Due</th><th>Applied</th><th>Balance</th></tr></thead><tbody>');

    FOR b IN (
        WITH alloc_curr AS (
            SELECT UPPER(TRIM(NVL(lt.short_code, 'ID_' || TO_CHAR(lt.lt_id)))) AS short_code,
                   MAX(lt.leave_type_name) AS leave_type_name,
                   SUM(NVL(la.allocated_days, 0)) AS allocated_days
              FROM leave_allocation la
              JOIN leave_types lt ON lt.lt_id = la.leave_type_id
             WHERE la.empid = l_emp_id
               AND la.allocation_year = l_app_year
               AND UPPER(TRIM(NVL(lt.short_code, '#'))) <> 'EC'
             GROUP BY UPPER(TRIM(NVL(lt.short_code, 'ID_' || TO_CHAR(lt.lt_id))))
        ),
        el_prior_opening AS (
            SELECT NVL(SUM(val_days), 0) AS opening_days, COUNT(*) AS has_el_history
              FROM (
                  SELECT NVL(la.allocated_days, 0) AS val_days
                    FROM leave_allocation la JOIN leave_types lt ON lt.lt_id = la.leave_type_id
                   WHERE la.empid = l_emp_id AND UPPER(TRIM(lt.short_code)) = 'EL'
                     AND la.allocation_year < l_app_year
                  UNION ALL
                  SELECT CASE WHEN l.event_kind = 'OPENING' THEN NVL(l.adjustment_days, 0)
                              WHEN l.event_kind IN ('LEAVE', 'ENCASHMENT') THEN -NVL(l.source_days, 0) ELSE 0 END
                    FROM hr_el_legacy_event l
                   WHERE l.empid = l_emp_id AND l.active_flag = 'Y' AND l.event_year < l_app_year
                  UNION ALL
                  SELECT -NVL(lc.consumed_days, 0)
                    FROM leave_consumption lc JOIN leave_types lt ON lt.lt_id = lc.leave_type_id
                   WHERE lc.empid = l_emp_id AND UPPER(TRIM(lt.short_code)) IN ('EL', 'EC')
                     AND NVL(lc.consum_year, EXTRACT(YEAR FROM NVL(lc.start_date, lc.consumption_date))) < l_app_year
                  UNION ALL
                  SELECT -NVL(lfl.deduct_days, 0)
                    FROM leave_for_late lfl
                   WHERE lfl.empid = l_emp_id AND lfl.status <> 'CANCELLED'
                     AND UPPER(TRIM(lfl.leave_type)) = 'EL' AND lfl.deduct_year < l_app_year
              )
        ),
        el_curr_open_adj AS (
            SELECT NVL(SUM(l.adjustment_days), 0) AS adj_days, COUNT(*) AS has_curr_adj
              FROM hr_el_legacy_event l
             WHERE l.empid = l_emp_id AND l.active_flag = 'Y'
               AND l.event_kind = 'OPENING' AND l.event_year = l_app_year
               AND ((l_self_cons_id IS NULL AND l_app_status IN ('D', 'P', 'F'))
                    OR TRUNC(l.event_date) <= l_app_start_date)
        ),
        availed_curr AS (
            SELECT short_code, SUM(NVL(days, 0)) AS availed_days
              FROM (
                  SELECT CASE WHEN UPPER(TRIM(lt.short_code)) = 'EC' THEN 'EL'
                              ELSE UPPER(TRIM(NVL(lt.short_code, 'ID_' || TO_CHAR(lt.lt_id)))) END AS short_code,
                         lc.consumed_days AS days
                    FROM leave_consumption lc JOIN leave_types lt ON lt.lt_id = lc.leave_type_id
                   WHERE lc.empid = l_emp_id
                     AND NVL(lc.consum_year, EXTRACT(YEAR FROM NVL(lc.start_date, lc.consumption_date))) = l_app_year
                     AND (lc.leave_id IS NULL OR lc.leave_id <> l_leave_id)
                     AND (l_self_cons_id IS NULL OR lc.consumption_id <> l_self_cons_id)
                     AND (CASE
                         WHEN l_self_cons_id IS NOT NULL THEN
                             CASE WHEN lc.leave_id IS NOT NULL THEN
                                      CASE WHEN lc.consumption_id < l_self_cons_id THEN 1 ELSE 0 END
                                  ELSE
                                      CASE WHEN lc.consumption_id < l_self_cons_id
                                             OR TRUNC(NVL(lc.start_date, lc.consumption_date)) < l_app_start_date
                                           THEN 1 ELSE 0 END
                             END
                         WHEN l_app_status IN ('D', 'P', 'F') THEN 1
                         ELSE
                             CASE WHEN lc.leave_id IS NOT NULL THEN
                                      CASE WHEN TRUNC(NVL(lc.consumption_date, lc.ent_date)) < l_ref_cutoff_date
                                             OR (TRUNC(NVL(lc.consumption_date, lc.ent_date)) = l_ref_cutoff_date
                                                 AND lc.leave_id < l_leave_id)
                                           THEN 1 ELSE 0 END
                                  ELSE
                                      CASE WHEN TRUNC(NVL(lc.start_date, lc.consumption_date)) < l_app_start_date
                                             OR (TRUNC(NVL(lc.start_date, lc.consumption_date)) = l_app_start_date
                                                 AND TRUNC(NVL(lc.consumption_date, lc.ent_date)) <= l_ref_cutoff_date)
                                           THEN 1 ELSE 0 END
                             END
                         END = 1)
                  UNION ALL
                  SELECT 'EL', l.source_days
                    FROM hr_el_legacy_event l
                   WHERE l.empid = l_emp_id AND l.active_flag = 'Y'
                     AND l.event_kind IN ('LEAVE', 'ENCASHMENT') AND l.event_year = l_app_year
                     AND ((l_self_cons_id IS NULL AND l_app_status IN ('D', 'P', 'F'))
                          OR TRUNC(l.event_date) < l_app_start_date)
                  UNION ALL
                  SELECT UPPER(TRIM(lfl.leave_type)), lfl.deduct_days
                    FROM leave_for_late lfl
                   WHERE lfl.empid = l_emp_id AND lfl.status <> 'CANCELLED'
                     AND UPPER(TRIM(lfl.leave_type)) IN ('CL', 'EL') AND lfl.deduct_year = l_app_year
                     AND ((l_self_cons_id IS NULL AND l_app_status IN ('D', 'P', 'F'))
                          OR lfl.deduct_month < l_app_start_yyyymm
                          OR (lfl.deduct_month = l_app_start_yyyymm
                              AND TRUNC(lfl.ent_date) <= l_ref_cutoff_date))
              )
             GROUP BY short_code
        ),
        type_universe AS (
            SELECT short_code, leave_type_name FROM alloc_curr
            UNION
            SELECT a.short_code,
                   NVL((SELECT MAX(lt.leave_type_name) FROM leave_types lt
                         WHERE UPPER(TRIM(lt.short_code)) = a.short_code), a.short_code)
              FROM availed_curr a
            UNION
            SELECT 'EL', NVL((SELECT MAX(lt.leave_type_name) FROM leave_types lt
                               WHERE UPPER(TRIM(lt.short_code)) = 'EL'), 'Earned Leave')
              FROM el_prior_opening p CROSS JOIN el_curr_open_adj c
             WHERE p.has_el_history > 0 OR c.has_curr_adj > 0
            UNION
            SELECT l_app_short_code, l_app_type_name FROM dual
        ),
        distinct_types AS (
            SELECT short_code, MAX(leave_type_name) AS leave_type_name FROM type_universe GROUP BY short_code
        ),
        balance_rows AS (
            SELECT dt.short_code, dt.leave_type_name,
                   NVL(ac.allocated_days, 0) AS raw_allocated_days,
                   CASE WHEN dt.short_code = 'EL'
                        THEN NVL(ep.opening_days, 0) + NVL(ac.allocated_days, 0) + NVL(ea.adj_days, 0)
                        ELSE NVL(ac.allocated_days, 0) END AS entitlement_days,
                   NVL(av.availed_days, 0) AS availed_days,
                   CASE WHEN dt.short_code = l_app_short_code THEN NVL(l_app_days, 0) ELSE 0 END AS applied_days,
                   CASE WHEN dt.short_code = l_app_short_code THEN 1 ELSE 0 END AS is_current_type
              FROM distinct_types dt
              LEFT JOIN alloc_curr ac ON ac.short_code = dt.short_code
              LEFT JOIN availed_curr av ON av.short_code = dt.short_code
              CROSS JOIN el_prior_opening ep
              CROSS JOIN el_curr_open_adj ea
        )
        SELECT short_code, leave_type_name, entitlement_days, availed_days,
               (entitlement_days - availed_days) AS due_days, applied_days,
               CASE WHEN is_current_type = 1 AND l_app_status = 'R' THEN (entitlement_days - availed_days)
                    ELSE (entitlement_days - availed_days) - applied_days END AS balance_days,
               is_current_type
          FROM balance_rows
         WHERE entitlement_days <> 0 OR raw_allocated_days <> 0 OR availed_days <> 0 OR is_current_type = 1
         ORDER BY CASE short_code WHEN 'CL' THEN 1 WHEN 'SL' THEN 2 WHEN 'EL' THEN 3 WHEN 'RL' THEN 4 ELSE 9 END,
                  leave_type_name
    ) LOOP
        l_bal_cnt := l_bal_cnt + 1;
        sys.htp.p('<tr' || CASE WHEN b.is_current_type = 1 THEN ' class="cur"' END || '>' ||
            '<td class="tl">' || esc(b.leave_type_name) || '</td>' ||
            '<td>' || fmt_days(b.entitlement_days) || '</td>' ||
            '<td>' || fmt_days(b.availed_days) || '</td>' ||
            '<td>' || fmt_days(b.due_days) || '</td>' ||
            '<td>' || fmt_days(b.applied_days) || '</td>' ||
            '<td' || CASE WHEN b.balance_days < 0 THEN ' class="neg"' END || '>' || fmt_days(b.balance_days) || '</td></tr>');
    END LOOP;

    IF l_bal_cnt = 0 THEN
        sys.htp.p('<tr><td colspan="6" class="empty-cell">No leave allocation found for ' || l_app_year || '.</td></tr>');
    END IF;
    sys.htp.p('</tbody></table>');
    IF l_app_status = 'R' THEN
        sys.htp.p('<div class="note">* This application was rejected; applied days are not deducted from Balance.</div>');
    END IF;

    sys.htp.p('<h3>Action Taken:</h3>' ||
        '<table class="rep-tbl" border="1" cellspacing="0" cellpadding="6" style="border-collapse:collapse;width:100%">' ||
        '<thead><tr><th>Forwarding</th><th>Forwarded By</th><th>Status</th><th>Comments</th><th>Approval Date</th></tr></thead><tbody>');

    FOR act IN (
        SELECT h.id, h.approver_level,
               CASE UPPER(TRIM(h.approver_level))
                   WHEN 'RP' THEN 'Reporting Person' WHEN 'HOD' THEN 'Head of Department'
                   WHEN 'PLANT_HEAD' THEN 'Plant Head' WHEN 'MANAGING_DIRECTOR' THEN 'Managing Director'
                   WHEN 'LEAVE_RECORD' THEN 'HRD' ELSE NVL(v.designation, h.approver_level) END AS level_label,
               NVL(v.designation, '') AS approver_desig,
               NVL(v.fullname, TRIM(e.f_name || ' ' || e.l_name)) AS approver_name,
               UPPER(TRIM(h.approval_status)) AS approval_status,
               INITCAP(LOWER(TRIM(h.approval_status))) AS status_label,
               h.comments, h.approval_date
          FROM leave_app_history h
          LEFT JOIN v_emp v ON v.emp_id = h.approver_id
          LEFT JOIN employees e ON e.id = h.approver_id
         WHERE h.leave_id = l_leave_id
           AND UPPER(TRIM(NVL(h.approval_status, '#'))) <> 'CANCELLED'
         ORDER BY CASE UPPER(TRIM(h.approver_level))
                      WHEN 'RP' THEN 10 WHEN 'HOD' THEN 20 WHEN 'PLANT_HEAD' THEN 20
                      WHEN 'MANAGING_DIRECTOR' THEN 20 WHEN 'LEAVE_RECORD' THEN 50 ELSE 99 END, h.id
    ) LOOP
        l_act_cnt := l_act_cnt + 1;
        IF act.approval_status = 'APPROVED'
           AND UPPER(TRIM(act.approver_level)) IN ('HOD', 'PLANT_HEAD', 'MANAGING_DIRECTOR') THEN
            l_approved_by := act.approver_name ||
                CASE WHEN act.approver_desig IS NOT NULL THEN ' (' || act.approver_desig || ')' END ||
                CASE WHEN act.approval_date IS NOT NULL
                     THEN ' - ' || TO_CHAR(act.approval_date, 'DD-MON-YYYY', 'NLS_DATE_LANGUAGE=ENGLISH') END;
        END IF;
        sys.htp.p('<tr><td class="tl">' || esc(act.level_label) || '</td>' ||
            '<td class="tl">' || esc(NVL(act.approver_name, '-')) || '</td>' ||
            '<td>' || esc(NVL(act.status_label, '-')) || '</td>' ||
            '<td class="tl">' || esc(act.comments) || '</td>' ||
            '<td>' || CASE WHEN act.approval_date IS NOT NULL
                           THEN TO_CHAR(act.approval_date, 'DD-MON-RR', 'NLS_DATE_LANGUAGE=ENGLISH') ELSE '' END || '</td></tr>');
    END LOOP;

    IF l_act_cnt = 0 THEN
        sys.htp.p('<tr><td colspan="5" class="empty-cell">No approval action recorded yet.</td></tr>');
    END IF;

    sys.htp.p('</tbody></table>' ||
        '<div class="approved"><p><strong>Approved by :</strong> ' ||
        CASE WHEN l_app_status = 'R' THEN 'Rejected'
             WHEN l_approved_by IS NOT NULL THEN esc(l_approved_by)
             ELSE '' END ||
        '</p></div></div></div>');
END;
