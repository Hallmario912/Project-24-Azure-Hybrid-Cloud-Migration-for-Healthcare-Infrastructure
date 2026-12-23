"""Generate the repeatable synthetic dataset and its SQL Server seed script."""

import argparse
import csv
from datetime import date, timedelta
from pathlib import Path


def patients():
    """One fictional visit per patient, without names or other real identifiers."""
    age_bands = ("18-29", "30-44", "45-64", "65+")
    for offset in range(1000):
        patient_id = offset + 1
        yield (
            patient_id,
            f"Synthetic patient {patient_id:04}",
            age_bands[offset % len(age_bands)],
            date(2030, 1, 1) + timedelta(days=offset % 90),
            "scheduled" if offset % 3 == 0 else "completed",
        )


def write_sql(path, records):
    with path.open("w", encoding="ascii", newline="\n") as file:
        file.write("SET XACT_ABORT ON;\nBEGIN TRANSACTION;\n")
        # Batches stay well under SQL Server's INSERT VALUES row limit.
        for start in range(0, len(records), 250):
            batch = records[start : start + 250]
            patient_values = [
                f"({pid}, N'{label}', '{band}')" for pid, label, band, _, _ in batch
            ]
            visit_values = [
                f"({pid}, {pid}, '{visit:%Y%m%d}', '{status}')"
                for pid, _, _, visit, status in batch
            ]
            for table_columns, values in (
                ("dbo.Patient (PatientId, SyntheticLabel, AgeBand)", patient_values),
                ("dbo.Visit (VisitId, PatientId, VisitDate, VisitStatus)", visit_values),
            ):
                file.write(f"INSERT INTO {table_columns} VALUES\n")
                file.write(",\n".join(values) + ";\n")
        file.write("COMMIT TRANSACTION;\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    records = tuple(patients())
    with (args.out / "synthetic-records.csv").open("w", encoding="utf-8", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(("PatientId", "SyntheticLabel", "AgeBand", "VisitDate", "VisitStatus"))
        writer.writerows(records)
    write_sql(args.out / "records-seed.sql", records)


if __name__ == "__main__":
    main()
