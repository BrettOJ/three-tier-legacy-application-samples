import os

import psycopg
from flask import Flask, jsonify, request
from psycopg.rows import dict_row

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 8192
# Open one PostgreSQL connection per request, scoped to its transaction.
DB = dict(host=os.environ["DB_HOST"], port=int(os.getenv("DB_PORT", "5432")),
          dbname=os.environ["DB_NAME"], user=os.environ["DB_USER"],
          password=os.environ["DB_PASSWORD"], connect_timeout=2,
          options="-c statement_timeout=3000", row_factory=dict_row)
FIELDS = "id, title, location, priority, status, version"


@app.errorhandler(psycopg.Error)
def unavailable(error):
    app.logger.warning("Database request failed (%s)", type(error).__name__)
    return "", 503


@app.get("/live")
def live():
    return "ok"


@app.get("/ready")
def ready():
    with psycopg.connect(**DB) as db:
        db.execute(f"SELECT {FIELDS} FROM work_orders LIMIT 0")
    return "ok"


@app.get("/orders")
def orders():
    with psycopg.connect(**DB) as db:
        return jsonify(db.execute(
            f"SELECT {FIELDS} FROM work_orders ORDER BY id DESC"
        ).fetchall())


def text_field(body, key):
    value = body.get(key)
    return value.strip() if isinstance(value, str) else ""


@app.post("/orders")
def create():
    body = request.get_json()
    if not isinstance(body, dict):
        return "", 400
    title, location = text_field(body, "title"), text_field(body, "location")
    priority = body.get("priority")
    if (not 3 <= len(title) <= 120 or not 1 <= len(location) <= 60
            or "\x00" in title + location or priority not in ("High", "Medium", "Low")):
        return "", 400

    with psycopg.connect(**DB) as db:
        order = db.execute(
            f"""INSERT INTO work_orders (title, location, priority)
                VALUES (%s, %s, %s) RETURNING {FIELDS}""",
            (title, location, priority)
        ).fetchone()
    return jsonify(order), 201


@app.post("/orders/<int:order_id>/advance")
def advance(order_id):
    body = request.get_json()
    version = body.get("version") if isinstance(body, dict) else None
    if type(version) is not int or not 1 <= version <= 2147483647:
        return "", 400

    # One conditional write keeps two operators from both advancing the same version.
    with psycopg.connect(**DB) as db:
        order = db.execute(
            f"""UPDATE work_orders
                SET status = CASE status WHEN 'New' THEN 'In progress'
                                         WHEN 'In progress' THEN 'Completed'
                                         ELSE 'New' END,
                    version = version + 1
                WHERE id = %s AND version = %s RETURNING {FIELDS}""",
            (order_id, version)
        ).fetchone()
        if order is None:
            exists = db.execute("SELECT 1 FROM work_orders WHERE id = %s", (order_id,)).fetchone()
            return "", 409 if exists else 404
    return jsonify(order)
