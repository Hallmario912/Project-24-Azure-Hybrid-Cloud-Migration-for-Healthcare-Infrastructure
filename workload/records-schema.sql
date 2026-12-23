SET XACT_ABORT ON;
BEGIN TRANSACTION;

CREATE TABLE dbo.Patient (
    PatientId int NOT NULL CONSTRAINT PK_Patient PRIMARY KEY,
    SyntheticLabel nvarchar(40) NOT NULL,
    AgeBand varchar(10) NOT NULL,
    CONSTRAINT CK_Patient_AgeBand CHECK (AgeBand IN ('18-29', '30-44', '45-64', '65+'))
);

CREATE TABLE dbo.Visit (
    VisitId int NOT NULL CONSTRAINT PK_Visit PRIMARY KEY,
    PatientId int NOT NULL CONSTRAINT FK_Visit_Patient REFERENCES dbo.Patient(PatientId),
    VisitDate date NOT NULL,
    VisitStatus varchar(12) NOT NULL,
    CONSTRAINT CK_Visit_Status CHECK (VisitStatus IN ('scheduled', 'completed'))
);
CREATE INDEX IX_Visit_Patient ON dbo.Visit(PatientId, VisitDate);

COMMIT TRANSACTION;
