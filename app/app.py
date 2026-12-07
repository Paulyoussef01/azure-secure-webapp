"""Small Flask app that proves the private network path App Service -> Private Endpoint -> Azure SQL works."""

import os
import socket

import pymssql
from flask import Flask, jsonify, render_template_string

if os.environ.get("APPLICATIONINSIGHTS_CONNECTION_STRING"):
    from azure.monitor.opentelemetry import configure_azure_monitor

    configure_azure_monitor()

app = Flask(__name__)

PAGE = """<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Azure Secure Web App</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 640px; margin: 3rem auto; padding: 0 1rem; color: #1b1b1b; }
    .card { border: 1px solid #ddd; border-radius: 8px; padding: 1rem 1.25rem; margin: 1rem 0; }
    .ok { color: #0a7d32; } .err { color: #b3261e; }
    code { background: #f3f3f3; padding: 0 .3rem; border-radius: 4px; }
  </style>
</head>
<body>
  <h1>Azure Secure Web App</h1>
  <p>Deployed with Bicep. The database has no public endpoint, so this page can only read it
     through the VNet and a private endpoint.</p>
  <div class="card">
    {% if error %}
      <p class="err"><strong>Database:</strong> not reachable</p>
      <p><code>{{ error }}</code></p>
    {% else %}
      <p class="ok"><strong>Database:</strong> connected over private endpoint</p>
      <p>This page has been visited <strong>{{ visits }}</strong> times.</p>
    {% endif %}
    <p><strong>SQL host resolves to:</strong> <code>{{ sql_ip }}</code> (private 10.10.2.x expected)</p>
  </div>
</body>
</html>"""


def get_connection():
    return pymssql.connect(
        server=os.environ["SQL_SERVER"],
        user=os.environ["SQL_USER"],
        password=os.environ["SQL_PASSWORD"],
        database=os.environ["SQL_DATABASE"],
        login_timeout=10,
        timeout=10,
        tds_version="7.4",
    )


def record_visit() -> int:
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                IF OBJECT_ID('dbo.visits') IS NULL
                    CREATE TABLE dbo.visits (
                        id INT IDENTITY PRIMARY KEY,
                        visited_at DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()
                    );
                INSERT INTO dbo.visits DEFAULT VALUES;
                SELECT COUNT(*) FROM dbo.visits;
                """
            )
            count = cur.fetchone()[0]
        conn.commit()
    return count


def resolve_sql_ip() -> str:
    try:
        return socket.gethostbyname(os.environ.get("SQL_SERVER", ""))
    except OSError as exc:
        return f"DNS lookup failed: {exc}"


@app.route("/")
def index():
    visits, error = None, None
    try:
        visits = record_visit()
    except (pymssql.Error, KeyError, OSError) as exc:
        # Expected failures: database/network errors or a missing app setting.
        # Shown on the page because this is a demo; a real app would log them instead.
        error = f"{type(exc).__name__}: {exc}"
    return render_template_string(PAGE, visits=visits, error=error, sql_ip=resolve_sql_ip())


@app.route("/health")
def health():
    # Lightweight on purpose: App Service health checks should not depend on the database.
    return jsonify(status="ok")


if __name__ == "__main__":
    app.run(debug=True)
