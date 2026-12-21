<#
  Section C - deploy QuickBite to the local Docker Desktop Kubernetes cluster.
  Images are pulled from Docker Hub (sharjeelch123/quickbite-*).
  The secret is built from .env, so no password is ever written to the k8s/ files.

  Usage (from the project folder):
    .\scripts\k8s_deploy.ps1            # deploy / update
    .\scripts\k8s_deploy.ps1 -Delete    # remove everything (namespace quickbite)
#>
param(
    [switch]$Delete,
    [string]$ManifestDir = "k8s"   # only changed for testing
)

$ErrorActionPreference = "Stop"
Set-Location (Split-Path -Parent $PSScriptRoot)

function Invoke-Kube {
    & kubectl @args
    if ($LASTEXITCODE -ne 0) { throw "kubectl $($args -join ' ') failed" }
}

Invoke-Kube config use-context docker-desktop | Out-Null

if ($Delete) {
    Invoke-Kube delete namespace quickbite --ignore-not-found
    return
}

# ---- read DB_NAME, DB_USER, DB_PASSWORD, ADMIN_KEY from .env ----
if (-not (Test-Path .env)) { throw ".env not found. Copy .env.example to .env first." }
$cfg = @{}
foreach ($line in Get-Content .env) {
    $line = $line.Trim()
    if ($line -match '^([A-Z_]+)=(.*)$') { $cfg[$Matches[1]] = $Matches[2].Trim() }
}
foreach ($k in 'DB_NAME', 'DB_USER', 'DB_PASSWORD', 'ADMIN_KEY') {
    if (-not $cfg[$k]) { throw "$k is missing in .env" }
}

Write-Host "`n== 1. Namespace ==" -ForegroundColor Cyan
Invoke-Kube apply -f "$ManifestDir/00-namespace.yaml"

Write-Host "`n== 2. Secret quickbite-secrets (from .env) ==" -ForegroundColor Cyan
$secretYaml = & kubectl -n quickbite create secret generic quickbite-secrets `
    "--from-literal=DB_NAME=$($cfg.DB_NAME)" `
    "--from-literal=DB_USER=$($cfg.DB_USER)" `
    "--from-literal=DB_PASSWORD=$($cfg.DB_PASSWORD)" `
    "--from-literal=ADMIN_KEY=$($cfg.ADMIN_KEY)" `
    --dry-run=client -o yaml
if ($LASTEXITCODE -ne 0) { throw "could not build the secret" }
$secretYaml | kubectl apply -f -
if ($LASTEXITCODE -ne 0) { throw "could not apply the secret" }

Write-Host "`n== 3. Database, backend and frontend ==" -ForegroundColor Cyan
Invoke-Kube apply -f "$ManifestDir/"

Write-Host "`n== 4. Waiting for rollout ==" -ForegroundColor Cyan
foreach ($d in 'db', 'api', 'web') {
    Invoke-Kube -n quickbite rollout status "deployment/$d" --timeout=240s
}

Write-Host "`n== 5. kubectl get pods ==" -ForegroundColor Cyan
Invoke-Kube -n quickbite get pods -o wide
Write-Host "`n== 6. kubectl get svc ==" -ForegroundColor Cyan
Invoke-Kube -n quickbite get svc

# ---- local IP = the IPv4 address of the adapter that has a default gateway ----
$ip = Get-NetIPConfiguration |
    Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
    ForEach-Object { $_.IPv4Address.IPAddress } |
    Select-Object -First 1

Write-Host "`nQuickBite is running on Kubernetes:" -ForegroundColor Green
Write-Host "  http://localhost:30080"
if ($ip) { Write-Host "  http://${ip}:30080   <- local IP link for the report" }
