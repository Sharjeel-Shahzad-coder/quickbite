<#
  Section C2 - deployment verification. Prints everything the paper asks to show:
  pods Running, services, images from Docker Hub, frontend -> backend,
  backend -> database, and load balancing across the api pods.

  Usage: .\scripts\k8s_verify.ps1
  Take one screenshot per numbered block.
#>
$ns = "quickbite"
Set-Location (Split-Path -Parent $PSScriptRoot)

function Get-PodName([string]$tier) {
    kubectl -n $ns get pod -l "tier=$tier" -o jsonpath="{.items[0].metadata.name}"
}

$web = Get-PodName frontend
$api = Get-PodName backend
$db  = Get-PodName database

Write-Host "`n== 1. Cluster node ==" -ForegroundColor Cyan
kubectl get nodes -o wide

Write-Host "`n== 2. Pods (all must be Running, READY 1/1) ==" -ForegroundColor Cyan
kubectl -n $ns get pods -o wide

Write-Host "`n== 3. Services ==" -ForegroundColor Cyan
kubectl -n $ns get svc

Write-Host "`n== 4. Deployments and storage ==" -ForegroundColor Cyan
kubectl -n $ns get deploy,pvc

Write-Host "`n== 5. Images pulled from Docker Hub ==" -ForegroundColor Cyan
kubectl -n $ns get pods -o custom-columns="POD:.metadata.name,IMAGE:.spec.containers[0].image,STATUS:.status.phase"

Write-Host "`n== 6. Frontend -> Backend ==" -ForegroundColor Cyan
Write-Host "web pod $web calls the api Service by name (http://api:5000/health):"
kubectl -n $ns exec $web -- wget -qO- http://api:5000/health
Write-Host "`nBrowser path through Nginx: http://localhost:30080/api/restaurants"
# Assign first: Windows PowerShell 5.1 passes a JSON array down the pipe as one object.
$restaurants = Invoke-RestMethod http://localhost:30080/api/restaurants
$restaurants | Select-Object id, name, cuisine, rating | Format-Table -AutoSize

Write-Host "== 7. Backend -> Database ==" -ForegroundColor Cyan
Write-Host "api pod $api connects to the db Service (host 'db'):"
kubectl -n $ns exec $api -- python -c "import os, psycopg2; c = psycopg2.connect(host=os.environ['DB_HOST'], dbname=os.environ['DB_NAME'], user=os.environ['DB_USER'], password=os.environ['DB_PASSWORD']); cur = c.cursor(); cur.execute('SELECT COUNT(*) FROM restaurants'); r = cur.fetchone()[0]; cur.execute('SELECT COUNT(*) FROM orders'); print('connected to', os.environ['DB_HOST'], '| restaurants:', r, '| orders:', cur.fetchone()[0])"
Write-Host "`nLatest orders, read directly in the db pod ${db}:"
# SQL goes in on stdin: Windows PowerShell 5.1 mangles double quotes inside native arguments.
"SELECT id, customer_name, total, status, created_at FROM orders ORDER BY id DESC LIMIT 5;" |
    kubectl -n $ns exec -i $db -- sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB'

Write-Host "== 8. Load balancing across the api pods (/health -> host) ==" -ForegroundColor Cyan
1..8 | ForEach-Object { (Invoke-RestMethod http://localhost:30080/health).host }
