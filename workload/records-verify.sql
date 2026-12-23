-- Run with sqlcmd via the local, disposable Test-LedgerMigration harness.
SET XACT_ABORT ON;
IF (SELECT COUNT(*) FROM dbo.Patient) <> 1000 OR (SELECT COUNT(*) FROM dbo.Visit) <> 1000
    THROW 50010, 'Expected 1,000 patients and 1,000 visits.', 1;
IF EXISTS (
    SELECT PatientId, SyntheticLabel, AgeBand FROM p24_ledger_fixture_source.dbo.Patient
    EXCEPT SELECT PatientId, SyntheticLabel, AgeBand FROM dbo.Patient
) OR EXISTS (
    SELECT VisitId, PatientId, VisitDate, VisitStatus FROM p24_ledger_fixture_source.dbo.Visit
    EXCEPT SELECT VisitId, PatientId, VisitDate, VisitStatus FROM dbo.Visit
)
    THROW 50011, 'Imported business columns differ from the source.', 1;
IF (SELECT COUNT(*) FROM sys.foreign_keys WHERE name = 'FK_Visit_Patient' AND is_disabled = 0) <> 1
   OR (SELECT COUNT(*) FROM sys.check_constraints
       WHERE name IN ('CK_Patient_AgeBand', 'CK_Visit_Status') AND is_disabled = 0) <> 2
   OR NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.Visit') AND name = 'IX_Visit_Patient')
    THROW 50012, 'The imported relationship, checks or index are missing.', 1;
IF $(ExpectedLedger) = 1
   AND (SELECT COUNT(*) FROM sys.tables WHERE schema_id = SCHEMA_ID('dbo')
       AND name IN ('Patient', 'Visit') AND ledger_type = 2) <> 2
    THROW 50013, 'Both imported tables must be updatable Ledger tables.', 1;

-- Exercise the application schema without leaving changes in the imported fixture.
BEGIN TRANSACTION;
UPDATE dbo.Visit SET VisitStatus = 'completed' WHERE VisitId = 1;
DELETE dbo.Visit WHERE VisitId = 2;
IF EXISTS (SELECT 1 FROM dbo.Visit WHERE VisitId = 2)
   OR NOT EXISTS (SELECT 1 FROM dbo.Visit WHERE VisitId = 1 AND VisitStatus = 'completed')
    THROW 50014, 'Imported visit updates or deletes failed.', 1;
ROLLBACK TRANSACTION;
