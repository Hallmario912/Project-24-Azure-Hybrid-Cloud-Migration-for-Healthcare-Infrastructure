"""Private, read-only records browser for the P24 synthetic lab."""

import argparse
import html
import os
import re
import ssl
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from fixture import patients


PAGE_SIZE = 25


def preview_rows(offset):
    records = tuple(patients())
    return len(records), records[offset : offset + PAGE_SIZE]


def azure_rows(server, offset):
    import pyodbc

    connection_string = (
        "Driver={ODBC Driver 18 for SQL Server};"
        f"Server=tcp:{server},1433;Database=p24-records;"
        "Authentication=ActiveDirectoryMsi;Encrypt=yes;TrustServerCertificate=no;"
    )
    with closing(pyodbc.connect(connection_string, timeout=5)) as connection:
        connection.timeout = 10
        cursor = connection.cursor()
        total = cursor.execute("SELECT COUNT(*) FROM dbo.Patient").fetchval()
        rows = cursor.execute(
            "SELECT p.PatientId, p.SyntheticLabel, p.AgeBand, v.VisitDate, v.VisitStatus "
            "FROM dbo.Patient AS p OUTER APPLY ("
            "  SELECT TOP (1) VisitDate, VisitStatus FROM dbo.Visit "
            "  WHERE PatientId = p.PatientId ORDER BY VisitDate DESC, VisitId DESC"
            ") AS v ORDER BY p.PatientId OFFSET ? ROWS FETCH NEXT ? ROWS ONLY",
            offset,
            PAGE_SIZE,
        ).fetchall()
    return total, rows


def page_html(rows, page, total, preview):
    mode = "Local preview" if preview else "Azure SQL"
    pages = max(1, (total + PAGE_SIZE - 1) // PAGE_SIZE)
    cells = "".join(
        "<tr>" + "".join(f"<td>{html.escape(str(value)) if value is not None else ''}</td>" for value in row)
        + "</tr>"
        for row in rows
    )
    previous = f'<a href="/?page={page - 1}">Previous</a>' if page > 1 else ""
    following = f'<a href="/?page={page + 1}">Next</a>' if page < pages else ""
    return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Healthcare records</title><link rel="stylesheet" href="/records.css"></head>
<body><main><header><h1>Healthcare records</h1><p>Synthetic lab data · {mode}</p></header>
<section aria-label="Patient records"><div class="summary">{total:,} patients</div>
<div class="table"><table><thead><tr><th scope="col">ID</th><th scope="col">Patient</th><th scope="col">Age band</th>
<th scope="col">Visit date</th><th scope="col">Visit status</th></tr></thead><tbody>{cells}</tbody></table></div>
<nav aria-label="Pages">{previous}<span>Page {page} of {pages}</span>{following}</nav>
</section></main></body></html>"""


def make_handler(fetch_rows, preview):
    stylesheet = Path(__file__).with_name("records.css").read_bytes()

    class RecordsHandler(BaseHTTPRequestHandler):
        def log_message(self, _format, *_args):
            # Keep request URLs and database errors out of the lab logs.
            pass

        def reply(self, status, body, content_type="text/plain; charset=utf-8"):
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'self'; frame-ancestors 'none'; base-uri 'none'")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            try:
                url = urlsplit(self.path)
                query = parse_qs(url.query, max_num_fields=4)
                page = int(query.get("page", ["1"])[0])
                if not 1 <= page <= 10000:
                    raise ValueError
            except ValueError:
                self.reply(400, b"Invalid page.\n")
                return
            if url.path == "/records.css":
                self.reply(200, stylesheet, "text/css; charset=utf-8")
                return
            if url.path != "/":
                self.reply(404, b"Not found.\n")
                return
            try:
                total, rows = fetch_rows((page - 1) * PAGE_SIZE)
            except Exception:
                if preview:
                    raise
                self.reply(503, b"The records database is unavailable.\n")
                return
            if page > max(1, (total + PAGE_SIZE - 1) // PAGE_SIZE):
                self.reply(404, b"Page not found.\n")
                return
            self.reply(200, page_html(rows, page, total, preview).encode("utf-8"), "text/html; charset=utf-8")

    return RecordsHandler


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--port", default=8443, type=int)
    parser.add_argument("--cert", required=True)
    parser.add_argument("--key", required=True)
    parser.add_argument("--sql-server", help="Azure SQL public-form FQDN resolved through Private Link")
    args = parser.parse_args()
    preview = args.sql_server is None
    if preview and args.bind != "127.0.0.1":
        parser.error("The synthetic preview binds only to 127.0.0.1.")
    if not preview:
        if not re.fullmatch(r"[a-z0-9-]+\.database\.windows\.net", args.sql_server):
            parser.error("Use the Azure SQL logical server FQDN.")
        import pyodbc

        if "ODBC Driver 18 for SQL Server" not in pyodbc.drivers():
            parser.error("Install Microsoft ODBC Driver 18 before using Azure SQL.")

    def fetch_rows(offset):
        return preview_rows(offset) if preview else azure_rows(args.sql_server, offset)

    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    with ThreadingHTTPServer((args.bind, args.port), make_handler(fetch_rows, preview)) as server:
        tls.load_cert_chain(args.cert, args.key, password=os.environ.pop("P24_TLS_KEY_PASSWORD", None))
        server.socket = tls.wrap_socket(server.socket, server_side=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
