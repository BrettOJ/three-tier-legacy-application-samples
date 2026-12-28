"""Use a real browser against the web server. No direct API or database calls."""
import sys

from playwright.sync_api import expect, sync_playwright

with sync_playwright() as playwright:
    browser = playwright.chromium.launch(channel="chrome")
    page = browser.new_page()
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(sys.argv[1])
    expect(page.get_by_role("heading", name="Work orders")).to_be_visible()
    page.get_by_role("button", name="New order").click()
    page.get_by_label("Task", exact=True).fill("Calibrate lobby sensor")
    page.get_by_label("Location", exact=True).fill("Lift hall")
    page.get_by_label("Priority", exact=True).select_option("High")
    page.get_by_role("button", name="Create order").click()
    row = page.locator("tbody tr").filter(has_text="Calibrate lobby sensor")
    expect(row).to_contain_text("New")
    expect(row).to_contain_text("High")
    row.locator(".advance").click()
    expect(row).to_contain_text("In progress")
    page.locator('[data-filter="Completed"]').click()
    expect(row).to_be_hidden()
    page.locator('[data-filter=""]').click()
    page.get_by_role("searchbox").fill("Lift hall")
    expect(page.locator("tbody tr:visible")).to_have_count(1)
    page.set_viewport_size({"width": 390, "height": 844})
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    row.locator(".advance").click()
    expect(row).to_contain_text("Completed")
    page.reload()
    expect(row).to_contain_text("Completed")
    assert not errors, errors
    browser.close()
    print("Browser checks passed (desktop and mobile width)")
