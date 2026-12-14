-- ============================================================================
-- Page 488: P488_APPROVAL_STATUS -> List of Values -> Type = SQL Query
-- Identical to Leave Page 422 (P_422 approval action LOV.sql).
-- Source Type = Null, Default = None, Value Required = No.
-- ============================================================================
SELECT 'APPROVE' AS display_value, 'APPROVE' AS return_value FROM dual
UNION ALL
SELECT 'REJECT'  AS display_value, 'REJECT'  AS return_value FROM dual;
