SET XACT_ABORT ON;
CREATE TABLE dbo.Patient (
    PatientId int NOT NULL PRIMARY KEY,
    SyntheticLabel nvarchar(40) NOT NULL
);
CREATE TABLE dbo.Visit (
    VisitId int NOT NULL PRIMARY KEY,
    PatientId int NOT NULL REFERENCES dbo.Patient(PatientId),
    VisitDate date NOT NULL,
    VisitStatus varchar(20) NOT NULL
        CHECK (VisitStatus IN ('scheduled', 'completed'))
);
INSERT dbo.Patient VALUES (1, N'Synthetic patient 001'), (2, N'Synthetic patient 002');
INSERT dbo.Visit VALUES (10, 1, '20300101', 'scheduled'), (20, 2, '20300102', 'completed');
