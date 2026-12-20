CREATE TABLE TOUR_REQ
(
  TOUR_ID        NUMBER,
  EMPID          NUMBER                         NOT NULL,
  APPLIED_DATE   DATE                           DEFAULT SYSDATE,
  T_START_DATE   DATE                           NOT NULL,
  T_END_DATE     DATE                           NOT NULL,
  PROPOSED_DAYS  NUMBER                         NOT NULL,
  TOUR_PURPOSE   VARCHAR2(255 BYTE)             NOT NULL,
  TOUR_ADDRESS   VARCHAR2(255 BYTE)             NOT NULL,
  TOUR_STATUS    VARCHAR2(10 BYTE)              DEFAULT 'p',
  COMMENTS       VARCHAR2(200 BYTE),
  ENT_DATE       DATE                           DEFAULT SYSDATE,
  ENT_BY         NUMBER,
  UPD_DATE       DATE,
  UPD_BY         NUMBER,
  COM_ID         NUMBER
);


ALTER TABLE TOUR_REQ ADD (
  PRIMARY KEY
  (TOUR_ID));


--  There is no statement for index HRMS.SYS_C0020535.
--  The object is created when the parent object is created.

CREATE OR REPLACE TRIGGER trg_tour_req_insert
    AFTER INSERT
    ON tour_req
    FOR EACH ROW
DECLARE
    -- declare variables to hold approver ids
    v_rep_person_id   NUMBER;
    v_hod_id          NUMBER;
    v_md_id           NUMBER := 222000789;                    -- example md id
--v_hr_id           NUMBER := 200007478; -- hr id, can be assigned as needed
BEGIN
    -- get the reporting person (rp) id from the emp_rp table
    BEGIN
        SELECT rep_person_id
          INTO v_rep_person_id
          FROM emp_rp
         WHERE emp_id = :new.empid AND status = '1';
    EXCEPTION
        WHEN NO_DATA_FOUND
        THEN
            v_rep_person_id := NULL; -- no reporting person, proceed without inserting rp approval history
    END;

    -- insert rp approval history if reporting person exists
    IF v_rep_person_id IS NOT NULL
    THEN
        INSERT INTO tour_app_history (tour_id,
                                      approver_level,
                                      approver_id,
                                      approval_status,
                                      approval_date,
                                      comments,
                                      ent_date,
                                      ent_by)
             VALUES (:new.tour_id,
                     'RP',
                     v_rep_person_id,
                     'PENDING', -- status is pending as it's waiting for rp approval
                     NULL,
                     'waiting for reporting person approval',
                     SYSDATE,
                     :new.ent_by);
    ELSE
        -- get hod id based on employee's department
        SELECT hod_id
          INTO v_hod_id
          FROM hod
         WHERE dept_id = (SELECT dept_id
                            FROM employees
                           WHERE id = :new.empid);

        -- if employee is not hod, forward to hod for approval
        IF v_hod_id <> :new.empid
        THEN
            INSERT INTO tour_app_history (tour_id,
                                          approver_level,
                                          approver_id,
                                          approval_status,
                                          approval_date,
                                          comments,
                                          ent_date,
                                          ent_by)
                 VALUES (:new.tour_id,
                         'HOD',
                         V_HOD_ID,
                         'PENDING', -- status is pending as it's waiting for hod approval
                         NULL,
                         'waiting for head of department (HOD) approval',
                         SYSDATE,
                         :new.ent_by);
        -- if employee is hod, forward to md for approval
        ELSIF v_hod_id = :new.empid
        THEN
            INSERT INTO tour_app_history (tour_id,
                                          approver_level,
                                          approver_id,
                                          approval_status,
                                          approval_date,
                                          comments,
                                          ent_date,
                                          ent_by)
                 VALUES (:new.tour_id,
                         'MD',
                         v_md_id,
                         'PENDING', -- status is pending as it's waiting for md approval
                         NULL,
                         'waiting for MD approval',
                         SYSDATE,
                         :new.ent_by);
        END IF;
    END IF;
END;
/


CREATE OR REPLACE TRIGGER TRG_TOUR_REQ_PK
    BEFORE INSERT OR UPDATE
    ON TOUR_REQ
    FOR EACH ROW
BEGIN
    IF :new.tour_id IS NULL
    THEN
        SELECT NVL (MAX (tour_id), 0) + 1 INTO :new.tour_id FROM tour_req;
    END IF;
END;
/
