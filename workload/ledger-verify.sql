SET XACT_ABORT ON;
IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE database_id = DB_ID() AND is_ledger_on = 1)
    THROW 50001, 'The target database is not Ledger-enabled.', 1;
IF (SELECT COUNT(*) FROM sys.tables WHERE schema_id = SCHEMA_ID('dbo')
    AND name IN ('Patient', 'Visit') AND ledger_type = 2) <> 2
    THROW 50002, 'Expected both fixture tables to be updatable Ledger tables.', 1;
IF (SELECT COUNT(*) FROM dbo.Patient) <> 2
   OR (SELECT COUNT(*) FROM dbo.Visit) <> 2
   OR NOT EXISTS (
       SELECT 1 FROM dbo.Visit v JOIN dbo.Patient p ON p.PatientId = v.PatientId
       WHERE v.VisitId = 10 AND p.SyntheticLabel = N'Synthetic patient 001'
       AND v.VisitDate = '20300101' AND v.VisitStatus = 'scheduled'
   )
    THROW 50003, 'Imported fixture rows do not match the source.', 1;
UPDATE dbo.Visit SET VisitStatus = 'completed' WHERE VisitId = 10;
DELETE dbo.Visit WHERE VisitId = 20;
IF EXISTS (SELECT 1 FROM dbo.Visit WHERE VisitId = 20)
   OR NOT EXISTS (SELECT 1 FROM dbo.Visit WHERE VisitId = 10 AND VisitStatus = 'completed')
    THROW 50004, 'Expected update and delete behavior on Ledger tables.', 1;
