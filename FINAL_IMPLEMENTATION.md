# QuickBite – Final-Term Lab Implementation Plan (CSC418)

**Student:** Sharjeel Shahzad, FA23-BSE-170
**Project:** QuickBite, the same 3-tier food delivery app used in the mid-term
**Repo:** https://github.com/Sharjeel-Shahzad-coder/quickbite

This file is the step-by-step plan for the final-term lab. It covers every section of the paper (A to E) in the order the work has to be done. Each step lists the exact files to create, the commands to run and the screenshot to take.

---

## 0. Where we start and what is missing

| Exam requirement | Mid-term state | Work still needed |
|---|---|---|
| Frontend / Backend / DB | Nginx frontend, Flask API and PostgreSQL 16 are all done | Nothing |
| **A1** Dockerfile for frontend, backend **and database** | Frontend and backend have Dockerfiles. The DB uses `postgres:16-alpine` directly. | Add `database/Dockerfile` with the schema built into the image |
| **A2** Compose with 3 services, a common network and persistent DB | Done (`pgdata` volume, `backend` and `frontend` networks) | Build the DB from the new Dockerfile, use Docker Hub image names, add a shared `quickbite-net` network |
| **B** CI/CD (build, test, push, deploy) plus triggers | None | `.github/workflows/ci-cd.yml` and backend API tests |
| **C** Kubernetes on Docker, images from Docker Hub, local IP link | None | `k8s/` manifests, a Docker Desktop Kubernetes cluster and a NodePort |
| **D** Selenium (at least 3 tests) | 6 tests exist | Add 3 more (navigation, API through the frontend, search). Save screenshots automatically. Run them against Kubernetes. |
| **E** Report and zip | Mid-term report only | Final report, `screenshots/` folder, `FA23-BSE-170.zip` |

The AWS EC2/ALB/ASG setup from the mid-term is **not needed** for the final. Shut those resources down (or leave them stopped) so they do not cost money.

---

## 1. Prerequisites (do these first, about 10 minutes)

1. **Docker Desktop** is running: `docker --version` and `docker compose version`.
2. **Docker Hub account.** Sign in at hub.docker.com, then go to *Account settings → Personal access tokens → Generate new token* with **Read & Write** access. Copy the token.
3. **GitHub repository secrets.** Go to *repo → Settings → Secrets and variables → Actions → New repository secret*:
   - `DOCKERHUB_USERNAME`: your Docker Hub username
   - `DOCKERHUB_TOKEN`: the token from step 2
4. **Enable Kubernetes in Docker Desktop:** *Settings → Kubernetes → Enable Kubernetes*. Choose **kubeadm** (single node), then *Apply & restart*. Check it with:
   ```powershell
   kubectl config use-context docker-desktop
   kubectl get nodes        # STATUS = Ready
   ```
5. **Pick the Docker Hub user name used in this plan.** Everywhere below, `sharjeelch123` means your real Docker Hub username. After creating the files, replace it in every file at once:
   ```powershell
   $u = "your-dockerhub-username"
   Get-ChildItem k8s\*.yaml, docker-compose.yml | ForEach-Object { (Get-Content $_) -replace 'sharjeelch123', $u | Set-Content -Encoding utf8 $_ }
   ```
6. Create the screenshots folder structure (see section 7):
   ```powershell
   New-Item -ItemType Directory -Force screenshots\A-containerization, screenshots\B-cicd, screenshots\C-kubernetes, screenshots\D-selenium, screenshots\E-report
   ```

---

## 2. Final folder structure (target)

```
quickbite/
├── .github/workflows/ci-cd.yml          ← NEW  (Section B)
├── backend/
│   ├── Dockerfile
│   ├── app.py                           ← small change (LOG_DIR)
│   ├── requirements.txt
│   ├── requirements-dev.txt             ← NEW  (pytest)
│   └── tests/test_api.py                ← NEW  (API tests for CI)
├── database/                            ← NEW  (Section A1)
│   ├── Dockerfile
│   └── schema.sql                       ← moved from backend/
├── frontend/
│   ├── Dockerfile
│   ├── .dockerignore                    ← NEW
│   └── nginx.conf, *.html, css/, js/
├── k8s/                                 ← NEW  (Section C)
│   ├── 00-namespace.yaml
│   ├── 01-database.yaml
│   ├── 02-backend.yaml
│   └── 03-frontend.yaml
├── tests/
│   ├── conftest.py                      ← add screenshot fixture
│   ├── test_selenium.py                 ← add tests 07–09
│   └── requirements.txt
├── screenshots/                         ← NEW  (evidence for every section)
├── docker-compose.yml                   ← updated
├── FINAL_IMPLEMENTATION.md              ← this file
└── README.md                            ← add K8s + CI sections
```

---

## 3. SECTION A: Containerization (10 marks)

### A1.1 Database Dockerfile (new)

Move the schema so it lives next to the DB Dockerfile:
```powershell
New-Item -ItemType Directory -Force database
git mv backend/schema.sql database/schema.sql
```

**`database/Dockerfile`**
```dockerfile
# QuickBite database image: PostgreSQL 16 with the schema and seed data built in.
FROM postgres:16-alpine
LABEL org.opencontainers.image.title="quickbite-db" \
      org.opencontainers.image.description="PostgreSQL 16 with QuickBite schema and seed data"
# Scripts in this folder run once, the first time the data directory is empty.
COPY schema.sql /docker-entrypoint-initdb.d/01-schema.sql
EXPOSE 5432
# -h 127.0.0.1 makes the check pass only once the real server is up,
# not while the temporary init server (unix socket only) is running.
HEALTHCHECK --interval=5s --timeout=3s --retries=10 \
  CMD pg_isready -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" || exit 1
```

Building the schema into the image means the same image works in Compose, CI and Kubernetes. No bind mount or ConfigMap is needed.

### A1.2 Backend: one small change (needed by CI)

`app.py` always writes logs to `/app/logs`. A GitHub runner cannot create that path, so make the folder configurable. In **`backend/app.py`**, replace:
```python
os.makedirs("/app/logs", exist_ok=True)
...
handlers=[logging.StreamHandler(), logging.FileHandler("/app/logs/orders.log")],
```
with:
```python
LOG_DIR = os.getenv("LOG_DIR", "/app/logs")
os.makedirs(LOG_DIR, exist_ok=True)
...
handlers=[logging.StreamHandler(), logging.FileHandler(os.path.join(LOG_DIR, "orders.log"))],
```
The backend Dockerfile stays as it is: multi-stage, non-root and with a HEALTHCHECK.

### A1.3 Frontend `.dockerignore` (new)

**`frontend/.dockerignore`**
```
.dockerignore
*.md
.git
```

### A2. Updated `docker-compose.yml`

Changes from the mid-term version:
- `db` is now **built** from `./database` (A1). The schema bind mount is removed.
- Image names point to Docker Hub (`sharjeelch123/quickbite-*`) so the same tags can be pushed.
- A single **common network `quickbite-net`** connects all three services, as the paper asks. The two tier networks stay for isolation.
- The `pgdata` named volume persists the database.

```yaml
services:
  db:
    build: ./database
    image: sharjeelch123/quickbite-db:${TAG:-latest}
    container_name: quickbite-db
    restart: unless-stopped
    environment:
      POSTGRES_DB: ${DB_NAME}
      POSTGRES_USER: ${DB_USER}
      POSTGRES_PASSWORD: ${DB_PASSWORD}
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -h 127.0.0.1 -U ${DB_USER} -d ${DB_NAME}"]
      interval: 5s
      timeout: 3s
      retries: 10
    networks: [quickbite-net, backend]

  api:
    build: ./backend
    image: sharjeelch123/quickbite-api:${TAG:-latest}
    container_name: quickbite-api
    restart: unless-stopped
    environment:
      DB_HOST: db
      DB_NAME: ${DB_NAME}
      DB_USER: ${DB_USER}
      DB_PASSWORD: ${DB_PASSWORD}
      ADMIN_KEY: ${ADMIN_KEY}
    volumes:
      - applogs:/app/logs
    depends_on:
      db:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "python", "-c", "import urllib.request as u; u.urlopen('http://localhost:5000/health')"]
      interval: 10s
      timeout: 3s
      retries: 5
    networks: [quickbite-net, backend, frontend]

  web:
    build: ./frontend
    image: sharjeelch123/quickbite-web:${TAG:-latest}
    container_name: quickbite-web
    restart: unless-stopped
    ports:
      - "80:80"
    depends_on:
      api:
        condition: service_healthy
    networks: [quickbite-net, frontend]

volumes:
  pgdata:
  applogs:

networks:
  quickbite-net:
    name: quickbite-net
  backend:
  frontend:
```

> Keep `.env` exactly as before (DB_NAME, DB_USER, DB_PASSWORD, ADMIN_KEY). The existing `pgdata` volume already holds data, so the schema script will not run again. That is expected and shows persistence. To demonstrate a fresh initialisation from the new DB image, run `docker compose down -v` once (this **deletes** the data).

### A3. Run and verify

```powershell
docker compose build
docker images | Select-String quickbite
docker compose up -d
docker compose ps
docker network inspect quickbite-net --format "{{range .Containers}}{{.Name}} {{end}}"
docker volume inspect quickbite_pgdata
curl.exe http://localhost/health
```
Persistence check (same as the mid-term, repeated for the new DB image):
```powershell
docker exec quickbite-db psql -U quickbite -d quickbite -c "SELECT COUNT(*) FROM orders;"
docker compose down            # no -v
docker compose up -d
docker exec quickbite-db psql -U quickbite -d quickbite -c "SELECT COUNT(*) FROM orders;"   # same count
```

**Screenshots → `screenshots/A-containerization/`**
| File | Must show |
|---|---|
| `A01_dockerfile_frontend.png` | `frontend/Dockerfile` open in VS Code |
| `A02_dockerfile_backend.png` | `backend/Dockerfile` |
| `A03_dockerfile_database.png` | `database/Dockerfile` |
| `A04_docker_compose_yml.png` | `docker-compose.yml` (scroll and take two shots if needed: `A04a`, `A04b`) |
| `A05_compose_build.png` | `docker compose build` finishing with 3 images built |
| `A06_docker_images.png` | `docker images` listing `quickbite-web`, `quickbite-api`, `quickbite-db` |
| `A07_containers_running.png` | **`docker compose ps`, all 3 Up (healthy)** ← required by the paper |
| `A08_common_network.png` | `docker network inspect quickbite-net` showing all 3 containers |
| `A09_volume_persistence.png` | Order count before and after `down` / `up` is the same |
| `A10_app_localhost.png` | Browser at `http://localhost` showing the restaurant list |

---

## 4. SECTION B: CI/CD Automation with GitHub Actions (10 marks)

GitHub Actions is used because the code is already on GitHub. Jenkins would need its own server.

### B1.1 Backend API tests (the "automated tests" stage)

**`backend/requirements-dev.txt`**
```
pytest>=8.0
```

**`backend/tests/test_api.py`**
```python
"""API tests for QuickBite. Run against a real PostgreSQL built from database/Dockerfile."""
import os

import pytest

os.environ.setdefault("LOG_DIR", "/tmp/quickbite-logs")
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
```

Run locally first (with the Compose DB exposed, or skip and let CI run it):
```powershell
cd backend; $env:DB_HOST="localhost"; python -m pytest tests -v; cd ..
```
(This needs port `5432:5432` on `db`. Testing only in CI is fine.)

### B1.2 Pipeline file

**`.github/workflows/ci-cd.yml`**
```yaml
name: QuickBite CI/CD

# B2: trigger configuration
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
  workflow_dispatch:

# The Docker Hub username is not secret; keeping it as a plain value keeps the
# image names readable in the logs (secrets are shown as ***).
env:
  IMAGE_PREFIX: sharjeelch123

jobs:
  # ---------------- Stage 1: Build (frontend + backend + db) ----------------
  build:
    name: "1. Build (frontend + backend)"
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
      - name: Backend - install dependencies and compile
        run: |
          pip install -r backend/requirements.txt
          python -m compileall -q backend
      - name: Backend - build Docker image
        run: docker build -t quickbite-api:ci backend
      - name: Database - build Docker image
        run: docker build -t quickbite-db:ci database
      - name: Frontend - build Docker image
        run: docker build -t quickbite-web:ci frontend
      - name: Frontend - validate Nginx configuration
        run: docker run --rm --add-host api:127.0.0.1 quickbite-web:ci nginx -t

  # ---------------- Stage 2a: API tests (pytest + real PostgreSQL) ----------
  api-tests:
    name: "2a. Automated tests - API (pytest)"
    needs: build
    runs-on: ubuntu-latest
    env:
      DB_HOST: localhost
      DB_NAME: quickbite
      DB_USER: quickbite
      DB_PASSWORD: ci_password
      ADMIN_KEY: ci-admin-key
      LOG_DIR: /tmp/quickbite-logs
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
      - name: Start test database from database/Dockerfile
        run: |
          docker build -t quickbite-db:ci database
          docker run -d --name testdb -p 5432:5432 \
            -e POSTGRES_DB=$DB_NAME -e POSTGRES_USER=$DB_USER -e POSTGRES_PASSWORD=$DB_PASSWORD \
            quickbite-db:ci
          for i in $(seq 1 30); do
            docker exec testdb pg_isready -h 127.0.0.1 -U $DB_USER -d $DB_NAME && break
            sleep 2
          done
      - name: Run API tests
        working-directory: backend
        run: |
          pip install -r requirements.txt -r requirements-dev.txt
          python -m pytest tests -v --junitxml=../reports/api-tests.xml
      - uses: actions/upload-artifact@v4
        if: always()
        with:
          name: api-test-results
          path: reports/

  # ---------------- Stage 2b: Selenium end-to-end tests ---------------------
  e2e-tests:
    name: "2b. Automated tests - Selenium E2E"
    needs: build
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
      - name: Start full stack with Docker Compose
        run: |
          cp .env.example .env
          docker compose up -d --build --wait
          docker compose ps
      - name: Run Selenium tests (headless Chrome)
        env:
          BASE_URL: http://localhost
          ADMIN_KEY: admin-secret-123
          SCREENSHOT_DIR: reports/screens
        run: |
          pip install -r tests/requirements.txt
          python -m pytest tests -v --html=reports/selenium-report.html --self-contained-html
      - uses: actions/upload-artifact@v4
        if: always()
        with:
          name: selenium-report
          path: reports/
      - name: Stop stack
        if: always()
        run: docker compose down -v

  # ---------------- Stage 3: Build & push images to Docker Hub --------------
  push:
    name: "3. Docker build & push"
    needs: [api-tests, e2e-tests]
    if: github.event_name != 'pull_request'
    runs-on: ubuntu-latest
    strategy:
      matrix:
        include:
          - { service: web, context: frontend }
          - { service: api, context: backend }
          - { service: db,  context: database }
    steps:
      - uses: actions/checkout@v4
      - uses: docker/setup-buildx-action@v3
      - uses: docker/login-action@v3
        with:
          username: ${{ secrets.DOCKERHUB_USERNAME }}
          password: ${{ secrets.DOCKERHUB_TOKEN }}
      - uses: docker/build-push-action@v6
        with:
          context: ${{ matrix.context }}
          push: true
          tags: |
            ${{ env.IMAGE_PREFIX }}/quickbite-${{ matrix.service }}:latest
            ${{ env.IMAGE_PREFIX }}/quickbite-${{ matrix.service }}:${{ github.sha }}

  # ---------------- Stage 4: Deploy to Kubernetes (kind staging cluster) ----
  deploy:
    name: "4. Deploy to Kubernetes"
    needs: push
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Create Kubernetes cluster (kind)
        uses: helm/kind-action@v1
        with:
          cluster_name: quickbite-staging
      - name: Create namespace and secret
        run: |
          kubectl apply -f k8s/00-namespace.yaml
          kubectl -n quickbite create secret generic quickbite-secrets \
            --from-literal=DB_NAME=quickbite \
            --from-literal=DB_USER=quickbite \
            --from-literal=DB_PASSWORD="$(openssl rand -hex 16)" \
            --from-literal=ADMIN_KEY=admin-secret-123
      - name: Apply manifests
        run: kubectl apply -f k8s/
      - name: Deploy the images built in this run
        run: |
          U=${{ env.IMAGE_PREFIX }}
          kubectl -n quickbite set image deployment/db  db=$U/quickbite-db:${{ github.sha }}
          kubectl -n quickbite set image deployment/api api=$U/quickbite-api:${{ github.sha }}
          kubectl -n quickbite set image deployment/web web=$U/quickbite-web:${{ github.sha }}
      - name: Wait for rollout
        run: |
          kubectl -n quickbite rollout status deployment/db  --timeout=180s
          kubectl -n quickbite rollout status deployment/api --timeout=180s
          kubectl -n quickbite rollout status deployment/web --timeout=180s
          kubectl -n quickbite get pods,svc -o wide
      - name: Smoke test (frontend -> backend -> database)
        run: |
          kubectl -n quickbite port-forward svc/web 8080:80 >/dev/null 2>&1 &
          for i in $(seq 1 20); do curl -fs http://localhost:8080/health && break; sleep 3; done
          curl -fs http://localhost:8080/health | grep '"status":"ok"'
          curl -fs http://localhost:8080/api/restaurants | grep 'Karahi Junction'
```

**Why the deploy stage uses kind:** GitHub's cloud runners cannot reach the Kubernetes cluster on your laptop. The pipeline therefore creates a temporary Kubernetes **staging** cluster (kind runs Kubernetes inside Docker), deploys the exact images it just pushed and smoke-tests them. The paper allows "Kubernetes (or staging server)". Section C then deploys the same Docker Hub images to the local Docker Desktop cluster.

*Optional extra (only if time allows):* register the laptop as a **self-hosted runner** and add a job with `runs-on: self-hosted` that runs `kubectl apply -f k8s/` against `docker-desktop`. Run that job only on `push` and never on `pull_request`, because this repository is public.

### B2. Trigger the pipeline

```powershell
git checkout -b final-term
git add .
git commit -m "Final term: DB Dockerfile, CI/CD pipeline, Kubernetes manifests, more Selenium tests"
git push -u origin final-term
# Open a Pull Request final-term -> main on GitHub  => runs stages 1, 2a, 2b (push/deploy skipped on PRs)
# Merge the PR                                      => push to main runs ALL 4 stages
```

**Screenshots → `screenshots/B-cicd/`**
| File | Must show |
|---|---|
| `B01_workflow_yaml.png` | `ci-cd.yml` with the `on:` triggers visible |
| `B02_github_secrets.png` | Repo → Settings → Secrets with the names `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN` (values hidden) |
| `B03_pr_trigger_run.png` | The run started by the **pull request** (trigger proof) |
| `B04_push_run_all_green.png` | **Run from the push to main: graph with all stages (1, 2a, 2b, 3×3, 4) green** ← required |
| `B05_build_stage_log.png` | Build job expanded |
| `B06_api_tests_log.png` | pytest output, 7 passed |
| `B07_selenium_ci_log.png` | Selenium job, 9 passed |
| `B08_push_stage_log.png` | build-push step showing the pushed tags |
| `B09_dockerhub_repos.png` | Docker Hub page with `quickbite-web`, `quickbite-api`, `quickbite-db` and the `latest` + SHA tags |
| `B10_deploy_stage_log.png` | Deploy job: `get pods,svc` and the smoke test output |

---

## 5. SECTION C: Kubernetes on Docker (10 marks)

The cluster is **Docker Desktop Kubernetes** (enabled in section 1). All images are pulled **from Docker Hub**. Nothing is built locally for this section.

> Service names must be `db` and `api`, because `nginx.conf` proxies to `http://api:5000` and the API connects to host `db`. Kubernetes DNS resolves these names inside the namespace, so no code changes are needed.

### C1.1 `k8s/00-namespace.yaml`
```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: quickbite
```

### C1.2 `k8s/01-database.yaml`
```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: pgdata
  namespace: quickbite
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 1Gi
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: db
  namespace: quickbite
  labels: { app: quickbite, tier: database }
spec:
  replicas: 1
  strategy: { type: Recreate }        # only one pod may own the volume
  selector:
    matchLabels: { app: quickbite, tier: database }
  template:
    metadata:
      labels: { app: quickbite, tier: database }
    spec:
      containers:
        - name: db
          image: sharjeelch123/quickbite-db:latest
          imagePullPolicy: Always
          ports: [{ containerPort: 5432 }]
          env:
            - name: POSTGRES_DB
              valueFrom: { secretKeyRef: { name: quickbite-secrets, key: DB_NAME } }
            - name: POSTGRES_USER
              valueFrom: { secretKeyRef: { name: quickbite-secrets, key: DB_USER } }
            - name: POSTGRES_PASSWORD
              valueFrom: { secretKeyRef: { name: quickbite-secrets, key: DB_PASSWORD } }
            - name: PGDATA
              value: /var/lib/postgresql/data/pgdata
          volumeMounts:
            - { name: data, mountPath: /var/lib/postgresql/data }
          readinessProbe:
            exec:
              command: ["sh", "-c", "pg_isready -h 127.0.0.1 -U \"$POSTGRES_USER\" -d \"$POSTGRES_DB\""]
            initialDelaySeconds: 5
            periodSeconds: 5
          resources:
            requests: { cpu: 100m, memory: 128Mi }
            limits:   { cpu: 500m, memory: 512Mi }
      volumes:
        - name: data
          persistentVolumeClaim: { claimName: pgdata }
---
apiVersion: v1
kind: Service
metadata:
  name: db
  namespace: quickbite
spec:
  type: ClusterIP
  selector: { app: quickbite, tier: database }
  ports: [{ port: 5432, targetPort: 5432 }]
```

### C1.3 `k8s/02-backend.yaml`
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: quickbite
  labels: { app: quickbite, tier: backend }
spec:
  replicas: 2
  selector:
    matchLabels: { app: quickbite, tier: backend }
  template:
    metadata:
      labels: { app: quickbite, tier: backend }
    spec:
      containers:
        - name: api
          image: sharjeelch123/quickbite-api:latest
          imagePullPolicy: Always
          ports: [{ containerPort: 5000 }]
          env:
            - { name: DB_HOST, value: db }
            - name: DB_NAME
              valueFrom: { secretKeyRef: { name: quickbite-secrets, key: DB_NAME } }
            - name: DB_USER
              valueFrom: { secretKeyRef: { name: quickbite-secrets, key: DB_USER } }
            - name: DB_PASSWORD
              valueFrom: { secretKeyRef: { name: quickbite-secrets, key: DB_PASSWORD } }
            - name: ADMIN_KEY
              valueFrom: { secretKeyRef: { name: quickbite-secrets, key: ADMIN_KEY } }
          readinessProbe:              # /health returns 503 until the DB answers
            httpGet: { path: /health, port: 5000 }
            initialDelaySeconds: 5
            periodSeconds: 5
          livenessProbe:               # TCP, so a DB outage does not restart the API
            tcpSocket: { port: 5000 }
            initialDelaySeconds: 15
            periodSeconds: 10
          resources:
            requests: { cpu: 100m, memory: 128Mi }
            limits:   { cpu: 500m, memory: 256Mi }
---
apiVersion: v1
kind: Service
metadata:
  name: api
  namespace: quickbite
spec:
  type: ClusterIP
  selector: { app: quickbite, tier: backend }
  ports: [{ port: 5000, targetPort: 5000 }]
```

### C1.4 `k8s/03-frontend.yaml`
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: quickbite
  labels: { app: quickbite, tier: frontend }
spec:
  replicas: 2
  selector:
    matchLabels: { app: quickbite, tier: frontend }
  template:
    metadata:
      labels: { app: quickbite, tier: frontend }
    spec:
      containers:
        - name: web
          image: sharjeelch123/quickbite-web:latest
          imagePullPolicy: Always
          ports: [{ containerPort: 80 }]
          readinessProbe:
            httpGet: { path: /, port: 80 }
            periodSeconds: 5
          livenessProbe:
            httpGet: { path: /, port: 80 }
            initialDelaySeconds: 10
            periodSeconds: 10
          resources:
            requests: { cpu: 50m, memory: 32Mi }
            limits:   { cpu: 250m, memory: 128Mi }
---
apiVersion: v1
kind: Service
metadata:
  name: web
  namespace: quickbite
spec:
  type: NodePort
  selector: { app: quickbite, tier: frontend }
  ports:
    - port: 80
      targetPort: 80
      nodePort: 30080
```

### C1.5 Deploy to the local cluster

**Do this only after the pipeline has pushed the images to Docker Hub** (Section B, stage 3). The pods pull `sharjeelch123/quickbite-*:latest` from Docker Hub.

```powershell
docker compose down                  # free resources (keeps the pgdata volume)
.\scripts\k8s_deploy.ps1
```
`scripts/k8s_deploy.ps1` does all of this:
1. Switches to the `docker-desktop` context.
2. Creates the `quickbite` namespace.
3. Creates the secret `quickbite-secrets` from `.env`, so no password is ever written to `k8s/`.
4. Runs `kubectl apply -f k8s/`.
5. Waits for the db, api and web rollouts.
6. Prints `get pods` and `get svc`, plus the links.

Remove everything later with `.\scripts\k8s_deploy.ps1 -Delete`.

The same steps by hand, if the examiner asks:
```powershell
kubectl config use-context docker-desktop
kubectl apply -f k8s/00-namespace.yaml
kubectl -n quickbite create secret generic quickbite-secrets `
  --from-literal=DB_NAME=quickbite --from-literal=DB_USER=quickbite `
  --from-literal=DB_PASSWORD='<from .env>' --from-literal=ADMIN_KEY='<from .env>'
kubectl apply -f k8s/
kubectl -n quickbite rollout status deployment/api
```

### C1.6 Expose on a local IP and give a reachable link

- Local IP of this laptop (Wi-Fi): **192.168.18.28** (tested on 21-12-2026). Check it again with `ipconfig` on exam day, because it changes if you change network.
- **http://localhost:30080**
- **http://192.168.18.28:30080** ← the reachable link for the report (tested: HTTP 200)
- If a phone or another laptop on the same Wi-Fi cannot open it, allow the port (PowerShell **as Administrator**):
  ```powershell
  New-NetFirewallRule -DisplayName "QuickBite K8s 30080" -Direction Inbound -Protocol TCP -LocalPort 30080 -Action Allow
  ```
  Fallback: `kubectl -n quickbite port-forward --address 0.0.0.0 svc/web 8080:80`, then use `http://192.168.18.28:8080`.

### C2. Deployment verification

```powershell
.\scripts\k8s_verify.ps1
```
It prints 8 numbered blocks. Take one screenshot per block (or group them):
| Block | Shows |
|---|---|
| 1 | Cluster node Ready |
| 2 | **All pods Running, 1/1** |
| 3 | **Services**: db and api (ClusterIP), web (NodePort 80:30080) |
| 4 | Deployments 1/1, 2/2, 2/2 and PVC `pgdata` Bound |
| 5 | Every pod uses an image `sharjeelch123/quickbite-*` from Docker Hub |
| 6 | **Frontend → Backend**: web pod calls `http://api:5000/health`, and `/api/restaurants` through Nginx |
| 7 | **Backend → Database**: the api pod connects to host `db`, and the latest orders are read in the db pod |
| 8 | `/health` answered by different api pods (load balancing) |

Then place an order in the browser at the local IP link and run the `psql` query again. The new order row proves **browser → web → api → db**.

Extra checks worth showing:
- Load balancing: refresh `http://localhost:30080/health` a few times. `"host"` changes between the two api pod names.
- Self-healing: `kubectl -n quickbite delete pod $api`, then `kubectl -n quickbite get pods -w` shows a replacement pod.
- Scaling: `kubectl -n quickbite scale deployment/api --replicas=3`.
- Persistence: `kubectl -n quickbite delete pod $db`. The order is still there after the new pod starts (PVC).

**Screenshots → `screenshots/C-kubernetes/`**
| File | Must show |
|---|---|
| `C01_k8s_enabled_docker_desktop.png` | Docker Desktop → Kubernetes running |
| `C02_kubectl_get_nodes.png` | `kubectl get nodes -o wide` → Ready |
| `C03_manifests.png` | `k8s/` files open (one or more shots) |
| `C04_kubectl_apply.png` | `k8s_deploy.ps1` output: namespace, secret and all objects created, rollouts finished |
| `C05_kubectl_get_pods.png` | **`kubectl get pods -o wide`, all Running** ← required |
| `C06_kubectl_get_svc.png` | **`kubectl get svc`, with web NodePort 30080** ← required |
| `C07_images_from_dockerhub.png` | Block 5 of `k8s_verify.ps1` (images `sharjeelch123/quickbite-*`), optionally `kubectl -n quickbite describe pod -l tier=backend` *Pulled* events |
| `C08_ipconfig_local_ip.png` | `ipconfig` with the IPv4 address |
| `C09_app_on_local_ip.png` | **Browser at `http://<IPv4>:30080` showing the app** ← required |
| `C10_frontend_to_backend.png` | `wget http://api:5000/health` from the web pod, and `/api/restaurants` through 30080 |
| `C11_backend_to_database.png` | Order placed in browser → same row in `psql` from the db pod |
| `C12_health_host_balancing.png` | `/health` showing different api pod names |
| `C13_self_healing.png` | Deleted pod replaced automatically (optional, bonus) |

---

## 6. SECTION D: Selenium Automated Testing (5 marks)

The 6 mid-term tests are kept. Three new tests are added so each example in the paper is covered clearly:

| Test | Paper example covered |
|---|---|
| test_01 Home page lists restaurants | Verify homepage loads |
| test_02 Add item updates cart badge | Button behaviour |
| test_03 Checkout places order | Form behaviour |
| test_04 Tracking shows Placed | Frontend-to-backend |
| test_05 Admin login + status change | Login behaviour |
| test_06 /health reports ok | Backend health |
| **test_07 Nav links navigate between pages** (new) | Navigation |
| **test_08 Restaurants API through the frontend proxy** (new) | Frontend-to-backend API response |
| **test_09 Search filters the restaurant list** (new) | Form / input behaviour |

### D1.1 Add to the end of `tests/test_selenium.py`
```python
def test_07_navigation_links_work(driver):
    driver.get(BASE_URL + "/index.html")
    safe_click(driver, wait(driver).until(
        EC.element_to_be_clickable((By.CSS_SELECTOR, '#nav-links a[data-nav="track"]'))))
    wait(driver).until(EC.url_contains("track.html"))
    safe_click(driver, wait(driver).until(
        EC.element_to_be_clickable((By.CSS_SELECTOR, '#nav-links a[data-nav="admin"]'))))
    wait(driver).until(EC.url_contains("admin.html"))
    safe_click(driver, driver.find_element(By.ID, "cart-link"))
    wait(driver).until(EC.url_contains("cart.html"))


def test_08_api_response_through_frontend(driver):
    driver.get(BASE_URL + "/api/restaurants")
    body = wait(driver).until(EC.presence_of_element_located((By.TAG_NAME, "body"))).text
    import json
    data = json.loads(body)
    assert len(data) >= 4
    assert {"id", "name", "cuisine"} <= set(data[0])


def test_09_search_filters_restaurants(driver):
    driver.get(BASE_URL + "/index.html")
    wait(driver).until(EC.presence_of_element_located((By.CSS_SELECTOR, "#restaurant-list .restaurant-card")))
    box = driver.find_element(By.ID, "search")
    box.clear()
    box.send_keys("Karahi")
    wait(driver).until(lambda d: len(d.find_elements(By.CSS_SELECTOR, "#restaurant-list .restaurant-card")) == 1)
    assert "Karahi Junction" in driver.find_element(By.ID, "restaurant-list").text
    box.clear()
    box.send_keys("zzzz-no-match")
    wait(driver).until(lambda d: "No matches" in d.find_element(By.ID, "restaurant-list").text)
```
(Move `import json` to the top of the file with the other imports.)

### D1.2 Automatic screenshots: add to `tests/conftest.py`
Every test saves a screenshot of the browser at the end into `SCREENSHOT_DIR` (default `screenshots/D-selenium`). This produces the "running app" evidence automatically.
```python
@pytest.fixture(autouse=True)
def _screenshot_after_each_test(request):
    yield
    drv = request.node.funcargs.get("driver")
    if drv:
        folder = os.getenv("SCREENSHOT_DIR", os.path.join("screenshots", "D-selenium"))
        os.makedirs(folder, exist_ok=True)
        drv.save_screenshot(os.path.join(folder, request.node.name + ".png"))
```

### D2. Execution

```powershell
.\.venv\Scripts\Activate.ps1
pip install -r tests/requirements.txt

# 1) Against Docker Compose (http://localhost)
$env:BASE_URL="http://localhost"; $env:ADMIN_KEY="admin-secret-123"
pytest tests -v --html=reports/report-compose.html --self-contained-html

# 2) Against Kubernetes (local IP link) – main run for Section D
$env:BASE_URL="http://192.168.18.28:30080"
pytest tests -v --html=reports/report-k8s.html --self-contained-html
```
Selenium also runs automatically in CI (stage 2b).

**Screenshots → `screenshots/D-selenium/`**
| File | Must show |
|---|---|
| `D01_selenium_code.png` | `test_selenium.py` showing tests 07–09 |
| `D02_pytest_run_k8s.png` | **Terminal: `9 passed` against `http://<IPv4>:30080`** ← required |
| `D03_html_report.png` | `report-k8s.html` open in the browser, 9 Passed |
| `D04_pytest_run_ci.png` | (copy of B07) Selenium passing in GitHub Actions |
| `test_01_…png` … `test_09_…png` | Auto-generated browser screenshots of each test |

---

## 7. Screenshots folder (complete list)

```
screenshots/
├── A-containerization/   A01–A10
├── B-cicd/               B01–B10
├── C-kubernetes/         C01–C13
├── D-selenium/           D01–D04 + test_01..test_09 (auto)
└── E-report/             E01_final_folder_structure.png, E02_zip_file.png
```
Rules:
- Use **Win + Shift + S**, then save as PNG with the exact names above.
- Each terminal screenshot must show the **command and its output**, and ideally the path `C:\Users\sshar\...\quickbite`.
- The browser screenshots must show the **address bar** (localhost, local IP, GitHub, Docker Hub).
- Never show secret values (Docker Hub token, `.env` passwords).
- The CI screenshots must come from the **push-to-main** run where every stage is green.

---

## 8. SECTION E: Report and Submission (15 marks)

### E1. Report (Word → also export PDF): `FA23-BSE-170_DevOps_Final.docx`
Use the same style as the mid-term report. Suggested outline:
1. Title page: name, reg. no., course, instructor, date 21-12-2026
2. Introduction and objectives (continuation of the mid-term project)
3. Project overview: QuickBite architecture diagram (Browser → web (Nginx) → api (Flask) → db (Postgres)), tech stack table (add GitHub Actions, Docker Hub, Kubernetes, kind)
4. **Section A** Containerization: the 3 Dockerfiles explained, the compose file (network, volume, health checks), screenshots A01–A10
5. **Section B** CI/CD: pipeline diagram (Build → Tests → Push → Deploy), triggers, secrets, the reason for kind staging, screenshots B01–B10
6. **Section C** Kubernetes: cluster, manifests table (object, kind, purpose), the local IP link, verification of the 4 required points, screenshots C01–C13
7. **Section D** Selenium: test table (9 tests), safe_click and explicit waits, screenshots D01–D04
8. Problems faced and solutions (fill this in as you go; likely items: `/app/logs` permission in CI → LOG_DIR; NodePort not reachable from LAN → firewall rule / port-forward; `pg_isready` passing during init → `-h 127.0.0.1`; port 80 busy → `docker compose down`)
9. Conclusion
10. Appendix: links to the GitHub repo, the Actions run URL, the Docker Hub repos and the local app link

### E2. Update `README.md`
Add short sections: *Run with Kubernetes*, *CI/CD pipeline* (with a status badge `![CI](https://github.com/Sharjeel-Shahzad-coder/quickbite/actions/workflows/ci-cd.yml/badge.svg)`) and *Tests*.

### E3. Build the zip
```powershell
$dest = "$HOME\Desktop\FA23-BSE-170"
New-Item -ItemType Directory -Force $dest\source | Out-Null
robocopy . $dest\source /E /XD .venv .git .pytest_cache __pycache__ reports /XF .env
Copy-Item -Recurse screenshots $dest\screenshots
Copy-Item FA23-BSE-170_DevOps_Final.docx, FA23-BSE-170_DevOps_Final.pdf $dest\
Compress-Archive -Path $dest -DestinationPath "$HOME\Desktop\FA23-BSE-170.zip" -Force
```
Zip contents:
```
FA23-BSE-170.zip
└── FA23-BSE-170/
    ├── FA23-BSE-170_DevOps_Final.docx
    ├── FA23-BSE-170_DevOps_Final.pdf
    ├── screenshots/   (A, B, C, D, E)
    └── source/        (full project, no .env, no .venv)
```
Screenshots: `E01_final_folder_structure.png` (the folder in Explorer) and `E02_zip_file.png`.

### E4. Viva preparation (23 December 2026)
Be ready to explain:
- Multi-stage builds, the non-root user and HEALTHCHECK. Why the schema is baked into the DB image.
- Compose networks vs volumes. What `docker compose down -v` would do.
- Each pipeline stage. Why push and deploy are skipped on PRs. What `needs:` does. Where the secrets live.
- Deployment vs Pod vs Service. ClusterIP vs NodePort. Why the service names are `db` and `api`. PVC. Readiness vs liveness probe. Why the DB uses the `Recreate` strategy.
- How Selenium waits (explicit waits) and what `safe_click` solves.

---

## 9. Execution order and checklist

| # | Step | Section | Est. time |
|---|---|---|---|
| 1 | Prerequisites: Docker Hub token, GitHub secrets, enable K8s, screenshots folders | 1 | 10 min |
| 2 | `database/` Dockerfile, move schema, LOG_DIR change, frontend `.dockerignore` | A1 | 5 min |
| 3 | Update `docker-compose.yml`, replace `sharjeelch123`, build, up, verify, screenshots A | A2 | 10 min |
| 4 | Add Selenium tests 07–09 and the screenshot fixture, run against Compose | D | 10 min |
| 5 | Add `backend/tests`, `requirements-dev.txt`, `ci-cd.yml` | B1 | 10 min |
| 6 | Push branch → PR run → merge → push run with all stages green, Docker Hub check, screenshots B | B2 | 15 min |
| 7 | `k8s/` manifests, secret, apply, local IP link, verification, screenshots C | C | 15 min |
| 8 | Run Selenium against the K8s link, screenshots D | D2 | 5 min |
| 9 | README, report, zip, screenshots E | E | rest |

Steps 3 and 6 must finish before step 7, because Kubernetes pulls the images that step 6 pushed to Docker Hub. If the pipeline is slow, push manually once so section C can start:
```powershell
docker login
docker compose build
docker compose push
```

**Final checklist**
- [ ] 3 Dockerfiles (frontend, backend, database)
- [ ] docker-compose.yml: 3 services, common network, `pgdata` volume
- [ ] Screenshot: all containers running
- [ ] Workflow with Build, Tests, Push, Deploy stages and push/PR triggers
- [ ] Screenshot: pipeline run with all stages completed
- [ ] Images on Docker Hub
- [ ] K8s cluster, deployed from Docker Hub, NodePort on a local IP with a working link
- [ ] Screenshots: `kubectl get pods`, `kubectl get svc`, the running app
- [ ] Proof that frontend → backend and backend → database work in the cluster
- [ ] At least 3 Selenium tests (9 in total), with code and a run screenshot
- [ ] Report (docx and pdf), source code, screenshots folder, `FA23-BSE-170.zip`
- [ ] No `.env`, tokens or passwords in the repo or the zip
