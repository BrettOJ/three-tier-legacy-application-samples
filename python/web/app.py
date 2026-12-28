import os

import requests
from flask import Flask, render_template, request

app = Flask(__name__, static_folder="assets")
app.config["MAX_CONTENT_LENGTH"] = 8192
API = os.environ["APP_URL"].rstrip("/")
TIMEOUT = (1, 4)


@app.errorhandler(requests.RequestException)
def unavailable(error):
    app.logger.warning("Application request failed (%s)", type(error).__name__)
    return "Work orders are unavailable. Please retry shortly.", 503


@app.get("/live")
def live():
    return "ok"


@app.get("/ready")
def ready():
    response = requests.get(API + "/ready", timeout=2, allow_redirects=False)
    return ("ok", 200) if response.status_code == 200 else ("", 503)


@app.get("/")
def index():
    response = requests.get(API + "/orders", timeout=TIMEOUT, allow_redirects=False)
    response.raise_for_status()
    return render_template("index.html", orders=response.json()), {"Cache-Control": "no-store"}


def submit(path):
    if request.mimetype != "application/json":
        return "", 415
    response = requests.post(API + path, json=request.get_json(),
                             timeout=TIMEOUT, allow_redirects=False)
    return "", response.status_code if response.status_code in (200, 201, 400, 404, 409) else 503


@app.post("/orders")
def create():
    return submit("/orders")


@app.post("/orders/<int:order_id>/advance")
def advance(order_id):
    return submit(f"/orders/{order_id}/advance")
