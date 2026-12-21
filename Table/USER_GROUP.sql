CREATE TABLE USER_GROUP
(
  ID          NUMBER,
  GROUP_NAME  VARCHAR2(50 BYTE),
  ENT_BY      NUMBER,
  ENT_DATE    DATE,
  UPD_BY      NUMBER,
  UPD_DATE    DATE
);




ALTER TABLE USER_GROUP ADD (
  CONSTRAINT USER_GROUP_PK
  PRIMARY KEY
  (ID));


CREATE OR REPLACE TRIGGER trg_user_group_pk
    BEFORE INSERT OR UPDATE
    ON user_group
    FOR EACH ROW
BEGIN
    IF :new.id IS NULL
    THEN
        SELECT NVL (MAX (id), 0) + 1 INTO :new.id FROM user_group;
    END IF;
END trg_user_group_pk;
/


SET DEFINE OFF;
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (8, 'Payroll', NULL, NULL, 1, 
    TO_DATE('9/30/2024 2:40:34 PM', 'MM/DD/YYYY HH:MI:SS AM'));
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (9, 'IT Officer', 0, TO_DATE('1/6/2025', 'MM/DD/YYYY'), NULL, 
    NULL);
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (10, 'Admin', 0, TO_DATE('1/6/2025', 'MM/DD/YYYY'), 555009129, 
    TO_DATE('9/17/2026 12:07:34 PM', 'MM/DD/YYYY HH:MI:SS AM'));
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (0, 'Default', NULL, NULL, NULL, 
    NULL);
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (1, 'Super Admin', NULL, NULL, 555009129, 
    TO_DATE('9/17/2026 12:07:29 PM', 'MM/DD/YYYY HH:MI:SS AM'));
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (2, 'HR', NULL, NULL, NULL, 
    NULL);
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (3, 'Accounts', NULL, NULL, NULL, 
    NULL);
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (4, 'Cheif Financial Officer', NULL, NULL, NULL, 
    NULL);
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (5, 'Director', NULL, NULL, 1, 
    TO_DATE('9/29/2024 2:47:57 PM', 'MM/DD/YYYY HH:MI:SS AM'));
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (6, 'Executive Director', NULL, NULL, NULL, 
    NULL);
Insert into USER_GROUP
   (ID, GROUP_NAME, ENT_BY, ENT_DATE, UPD_BY, 
    UPD_DATE)
 Values
   (7, 'Managing Director', NULL, NULL, NULL, 
    NULL);
COMMIT;
