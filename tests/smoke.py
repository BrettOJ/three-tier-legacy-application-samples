"""Exercise both HTTP processes against the disposable PostgreSQL instance."""
from concurrent.futures import ThreadPoolExecutor
from html import unescape
from urllib.error import HTTPError
from urllib.request import Request, urlopen
import json
import sys

web, api, phase = sys.argv[1:]
title = "Test <b>valve</b> & O'Neil – 东"
payload = {"title": title, "location": "Annex", "priority": "High"}


def call(url, obj=None, expect=200):
    body = json.dumps(obj).encode() if obj is not None else None
    req = Request(url, data=body, headers={"Content-Type": "application/json"})
    try:
        with urlopen(req, timeout=10) as response:
            status, data = response.status, response.read().decode()
    except HTTPError as exc:
        status, data = exc.code, exc.read().decode()
    if expect is None:
        return status
    assert status == expect, (url, status, expect, data[:250])
    return data


def orders():
    return json.loads(call(api + "/orders"))


def check_html():
    html = call(web + "/")
    assert title in unescape(html) and "<b>valve</b>" not in html, "Unescaped or missing task"


def initial():
    assert len(orders()) == 7
    assert "Main lobby" in call(web + "/")
    assert "function render()" in call(web + "/assets/desk.js")
    assert ".priority" in call(web + "/assets/desk.css")
    for url in (web, api):
        for changes in ({"title": "  "}, {"title": "x" * 121}, {"location": " "},
                        {"priority": "Unknown"}, {"title": 42}):
            call(url + "/orders", payload | changes, 400)
        call(url + "/orders/123456/advance", {"version": 1}, 404)
        call(url + "/orders/1001/advance", {"version": 0}, 400)
    assert len(orders()) == 7
    call(web + "/orders", payload, 201)
    new = orders()[0]
    assert all(new[k] == v for k, v in payload.items())
    assert (new["version"], new["status"]) == (1, "New")
    check_html()
    url = f"{web}/orders/{new['id']}/advance"
    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(pool.map(lambda _: call(url, {"version": 1}, None), range(2)))
    assert sorted(responses) == [200, 409], responses
    assert orders()[0]["status"] == "In progress"
    for version, state in [(2, "Completed"), (3, "New")]:
        call(url, {"version": version})
        saved = orders()[0]
        assert (saved["status"], saved["version"]) == (state, version + 1)
    # Modify a seeded row to check that re-running init.sql preserves changes too.
    call(web + "/orders/1001/advance", {"version": 1})


def restarted():
    rows = orders()
    match = [r for r in rows if r["title"] == title]
    assert len(match) == 1 and match[0]["version"] == 4
    assert next(r for r in rows if r["id"] == 1001)["status"] == "New"
    assert sum(r["id"] < 1010 for r in rows) == 7
    check_html()


for base in (api, web):
    call(base + "/live")
    call(base + "/ready", expect=503 if phase == "offline" else 200)
if phase == "initial":
    initial()
elif phase == "restarted":
    restarted()
elif phase == "offline":
    call(api + "/orders", expect=503)
    call(web + "/", expect=503)
else:
    raise ValueError(phase)
print(f"HTTP and PostgreSQL checks passed ({phase})")
