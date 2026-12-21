"""API tests for QuickBite. Run against a real PostgreSQL built from database/Dockerfile."""
import os
import tempfile

import pytest

os.environ.setdefault("LOG_DIR", os.path.join(tempfile.gettempdir(), "quickbite-logs"))
from app import app  # noqa: E402

ADMIN_KEY = os.getenv("ADMIN_KEY", "")


@pytest.fixture
def client():
    app.config["TESTING"] = True
    with app.test_client() as c:
        yield c


def test_health_reports_database_ok(client):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.get_json()["db"] is True


def test_restaurants_are_seeded(client):
    data = client.get("/api/restaurants").get_json()
    assert len(data) >= 4
    assert any(x["name"] == "Karahi Junction" for x in data)


def test_menu_returns_items(client):
    r = client.get("/api/restaurants/1/menu")
    assert r.status_code == 200
    body = r.get_json()
    assert body["restaurant"]["id"] == 1 and len(body["items"]) > 0


def test_unknown_restaurant_is_404(client):
    assert client.get("/api/restaurants/9999/menu").status_code == 404


def test_order_validation_rejects_empty_body(client):
    assert client.post("/api/orders", json={}).status_code == 400


def test_order_can_be_created_and_tracked(client):
    item_id = client.get("/api/restaurants/1/menu").get_json()["items"][0]["id"]
    r = client.post("/api/orders", json={
        "customer_name": "CI Bot", "phone": "0300-0000000",
        "address": "GitHub Actions runner", "items": [{"id": item_id, "qty": 2}]})
    assert r.status_code == 201
    oid = r.get_json()["order_id"]
    order = client.get(f"/api/orders/{oid}").get_json()
    assert order["status"] == "Placed" and order["items"][0]["qty"] == 2


def test_admin_endpoints_need_key(client):
    assert client.get("/api/admin/orders").status_code == 401
    ok = client.get("/api/admin/stats", headers={"X-Admin-Key": ADMIN_KEY})
    assert ok.status_code == 200 and ok.get_json()["orders"] >= 1
