# QuickBite - Food Delivery System (DevOps Lab Project)

![CI/CD](https://github.com/Sharjeel-Shahzad-coder/quickbite/actions/workflows/ci-cd.yml/badge.svg)

A multi-page food ordering app (Nginx frontend, Flask API, PostgreSQL). Mid-term: Docker Compose on AWS EC2 behind an ALB and Auto Scaling Group. Final term: three Dockerfiles, a GitHub Actions CI/CD pipeline, Docker Hub images, Kubernetes on Docker Desktop, and Selenium tests.

**Pages:** Restaurants, Menu, Cart + checkout, Order tracking (live status), Kitchen admin (stats + status updates).

## Architecture
```
Browser -> AWS ALB -> [EC2 #1 | EC2 #2]  (Auto Scaling Group, min 2 / max 3)
                        each runs Docker Compose:
                        web (Nginx + static pages) -> api (Flask/Gunicorn) -> db (PostgreSQL + pgdata volume)
Selenium (pytest) -> ALB DNS name
```
| Folder | Contents |
|---|---|
| `frontend/` | HTML/CSS/JS pages, Nginx config and Dockerfile |
| `backend/` | Flask REST API, multi-stage Dockerfile, API tests in `backend/tests/` |
| `database/` | PostgreSQL 16 Dockerfile with `schema.sql` (tables + seed data) built in |
| `docker-compose.yml` | web, api, db; common network `quickbite-net`; named volumes `pgdata` and `applogs` |
| `.github/workflows/ci-cd.yml` | CI/CD: build, API + Selenium tests, push to Docker Hub, deploy to Kubernetes |
| `k8s/` | Kubernetes manifests: namespace, db (PVC), api (2 replicas), web (NodePort 30080) |
| `tests/` | Selenium + pytest tests (9 tests) |
| `aws/user-data.sh` | Launch Template bootstrap script |
| `scripts/` | Linux setup, DB backup (cron), volume demo, `k8s_deploy.ps1` and `k8s_verify.ps1` |

## 1. Run locally (Task 3 and 5)
```bash
cp .env.example .env        # edit the passwords
docker compose up -d --build
docker compose ps           # all three should be healthy
```
Open http://localhost. Admin key is `ADMIN_KEY` from `.env`.
Useful evidence commands: `docker images`, `docker ps`, `docker logs quickbite-api`, `docker exec -it quickbite-api sh`.

## 2. Linux administration (Task 2)
On the EC2 instance run `bash scripts/linux_setup.sh`, then screenshot `ls -l`, `id deploy`, `df -h`, `free -m`, `systemctl status docker`.
Cron backup: `crontab -e` then `0 2 * * * /opt/quickbite/scripts/backup.sh`.

## 3. Docker volumes (Task 4)
Place an order in the app, then run `bash scripts/volume_demo.sh`. The order count is identical after `docker compose down` and `up` because data lives in the `pgdata` volume. (Never use `down -v` in the demo, it deletes the volume.)
Note: the Compose project name comes from the folder name, so keep the folder named `quickbite`, otherwise the volume is `<folder>_pgdata`.

## 4. AWS: ALB + Auto Scaling (Task 1)
1. **Push the project to GitHub** and set `REPO_URL` in `aws/user-data.sh`.
2. **Security groups:** `alb-sg` (inbound 80 from anywhere); `app-sg` (inbound 80 from `alb-sg` only, 22 from your IP).
3. **Launch Template:** Ubuntu 24.04, t3.micro, `app-sg`, paste `aws/user-data.sh` into *Advanced details > User data*.
4. **Target Group:** type Instances, HTTP 80, health check path `/health`.
5. **Application Load Balancer:** internet-facing, 2 AZs, `alb-sg`, listener HTTP 80 forwarding to the target group.
6. **Auto Scaling Group:** use the Launch Template, same 2 AZs, attach the target group, enable ELB health checks, min 2 / desired 2 / max 3, scaling policy *Target tracking - average CPU 50%*.
7. Wait about 5 minutes, check that both targets are *healthy*, then open `http://<ALB-DNS-name>`. The footer shows the instance hostname, so refresh to see traffic switch between instances.
8. **Demonstrate scaling:** on one instance run `sudo apt install -y stress && stress --cpu 2 --timeout 400`, or load-test the ALB with `hey -z 3m http://<ALB-DNS>/api/restaurants`. Screenshot the ASG *Activity* tab showing the new instance.

Each instance has its own database (as in the exam diagram). In production you would use a shared Amazon RDS database.

## 5. Selenium (Task 6)
```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r tests/requirements.txt
BASE_URL=http://<ALB-DNS-name> pytest tests -v --html=reports/report.html --self-contained-html
```
Needs Chrome installed on the machine running the tests (your laptop is fine). Set `ADMIN_KEY` if you changed it.
Tests cover: home page, cart badge, checkout, order tracking, admin status change, health endpoint, navigation links, API response through the frontend, search filter. A screenshot of each test is saved to `screenshots/D-selenium/` (set `SCREENSHOT_DIR` to change it).

## 6. CI/CD pipeline (GitHub Actions)
`.github/workflows/ci-cd.yml` runs on every push and pull request to `main`:
1. **Build:** compile the backend, build the web, api and db images, and check the Nginx config.
2. **Tests:** (a) API tests with pytest against a real database, (b) Selenium end-to-end tests against the Compose stack.
3. **Push:** push `sharjeelch123/quickbite-{web,api,db}` to Docker Hub with the tags `latest` and the commit SHA. This stage is skipped for pull requests.
4. **Deploy:** create a kind Kubernetes staging cluster, deploy the new images, and smoke-test `/health` and `/api/restaurants`.

The pipeline needs the repository secrets `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`.

## 7. Kubernetes on Docker Desktop
Turn on Kubernetes in Docker Desktop, then run:
```powershell
.\scripts\k8s_deploy.ps1      # secret from .env + kubectl apply -f k8s/ + wait + links
.\scripts\k8s_verify.ps1      # pods, services, frontend->backend, backend->database
.\scripts\k8s_deploy.ps1 -Delete
```
The app is at `http://localhost:30080` and at `http://<your-IPv4>:30080` on the local network.

## Evidence checklist (screenshots)
ALB + target group healthy, ASG settings and activity, `docker ps`/`docker images`, Dockerfile + compose in editor, volume demo output, Linux commands, Selenium pytest output and HTML report.

## API
`GET /health` | `GET /api/restaurants` | `GET /api/restaurants/<id>/menu` | `POST /api/orders` | `GET /api/orders/<id>` | admin (header `X-Admin-Key`): `GET /api/admin/orders`, `GET /api/admin/stats`, `PATCH /api/admin/orders/<id>/status`
