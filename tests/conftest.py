import os

import pytest


@pytest.hookimpl(tryfirst=True, hookwrapper=True)
def pytest_runtest_makereport(item, call):
    """When a test fails, save a screenshot and the page text into reports/."""
    outcome = yield
    report = outcome.get_result()
    if report.when == "call" and report.failed:
        drv = item.funcargs.get("driver")
        if drv:
            os.makedirs("reports", exist_ok=True)
            base = os.path.join("reports", item.name)
            drv.save_screenshot(base + ".png")
            with open(base + ".txt", "w", encoding="utf-8") as f:
                f.write(drv.current_url + "\n\n")
                f.write(drv.find_element("tag name", "body").text)
            print(f"\nSaved failure screenshot: {base}.png")

@pytest.fixture(autouse=True)
def _screenshot_after_each_test(request):
    """Save a browser screenshot after every test (evidence for the report)."""
    yield
    drv = request.node.funcargs.get("driver")
    if drv:
        folder = os.getenv("SCREENSHOT_DIR", os.path.join("screenshots", "D-selenium"))
        os.makedirs(folder, exist_ok=True)
        drv.save_screenshot(os.path.join(folder, request.node.name + ".png"))
