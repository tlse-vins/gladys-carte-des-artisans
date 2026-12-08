# Environnement de test Gladys + intégration Carte des artisans (Docker-in-Docker).
#
# 1. construit l'image de l'intégration, avec le manifest dans l'étiquette
#    io.gladysassistant.manifest (lue par l'installation « développeur ») ;
# 2. démarre le conteneur gladys-test (démon Docker interne) et y copie l'image ;
# 3. lance Gladys dans ce démon, en réseau host, sur le port 8800 ;
# 4. -Installer : crée le compte de test, la maison (Toulouse) et installe
#    ou met à jour l'intégration par l'API.
#
# Usage (PowerShell, depuis le dossier integration-gladys) :
#   powershell -ExecutionPolicy Bypass -File dev\lancer.ps1             construit, démarre, met l'image à jour
#   powershell -ExecutionPolicy Bypass -File dev\lancer.ps1 -Installer  idem + compte, maison et intégration
#   powershell -ExecutionPolicy Bypass -File dev\lancer.ps1 -Arreter    arrête (données gardées)
#   powershell -ExecutionPolicy Bypass -File dev\lancer.ps1 -Effacer    arrête et efface tout

param([switch]$Installer, [switch]$Arreter, [switch]$Effacer)

# Continue : sous PowerShell 5.1, Stop ferait échouer toute commande docker qui écrit sur stderr
$ErrorActionPreference = 'Continue'
$racine = Split-Path -Parent $PSScriptRoot
$compose = Join-Path $PSScriptRoot 'docker-compose.yml'
$image = 'carte-des-artisans-gladys:dev'
$api = 'http://localhost:8800/api/v1'
$compte = @{ email = 'test@example.com'; password = 'gladys-test-1234' }

function Test-Ok { if ($LASTEXITCODE -ne 0) { throw "échec (code $LASTEXITCODE)" } }

if ($Arreter -or $Effacer) {
  if ($Effacer) { docker compose -f $compose down -v } else { docker compose -f $compose down }
  exit $LASTEXITCODE
}

# 1. Image de l'intégration
docker build -t "$image-base" $racine; Test-Ok
# Le manifest (~70 Ko) dépasse la longueur d'une ligne de commande Windows :
# l'étiquette est ajoutée par un second Dockerfile
$manifest = Get-Content -Raw -Encoding UTF8 (Join-Path $racine 'gladys-assistant-integration.json') | ConvertFrom-Json | ConvertTo-Json -Depth 50 -Compress
$echappe = $manifest.Replace('\', '\\').Replace('"', '\"').Replace('$', '\$')
$dossier = Join-Path $env:TEMP 'gladys-manifest-label'
New-Item -ItemType Directory -Force $dossier | Out-Null
[IO.File]::WriteAllText((Join-Path $dossier 'Dockerfile'), "FROM $image-base`nLABEL io.gladysassistant.manifest=`"$echappe`"`n", (New-Object Text.UTF8Encoding $false))
docker build -t $image $dossier; Test-Ok
Remove-Item -Recurse -Force $dossier

# 2. Démon interne
docker compose -f $compose up -d; Test-Ok
$essais = 0
while ($true) {
  docker exec gladys-test docker info *> $null
  if ($LASTEXITCODE -eq 0) { break }
  if (++$essais -gt 30) { throw 'le démon Docker interne ne répond pas' }
  Start-Sleep -Seconds 2
}
# Copie de l'image dans le démon interne (tube de cmd : PowerShell 5.1 abîme les flux binaires)
cmd /c "docker save $image | docker exec -i gladys-test docker load"; Test-Ok

# 3. Gladys (réseau host du démon interne)
docker exec gladys-test docker inspect gladys *> $null
if ($LASTEXITCODE -ne 0) {
  docker exec gladys-test docker run -d --name gladys --restart unless-stopped --privileged --network host `
    --log-opt max-size=10m `
    -e NODE_ENV=production -e SERVER_PORT=8800 -e TZ=Europe/Paris `
    -e SQLITE_FILE_PATH=/var/lib/gladysassistant/gladys-production.db `
    -v /var/run/docker.sock:/var/run/docker.sock `
    -v /var/lib/gladysassistant:/var/lib/gladysassistant `
    gladysassistant/gladys:v5; Test-Ok
} else {
  docker exec gladys-test docker start gladys | Out-Null
}
$essais = 0
while ($true) {
  try { Invoke-WebRequest -ErrorAction Stop -UseBasicParsing -TimeoutSec 3 'http://localhost:8800/' | Out-Null; break } catch {}
  if (++$essais -gt 60) { throw 'Gladys ne répond pas sur le port 8800' }
  Start-Sleep -Seconds 3
}

# 4. Compte, maison et intégration
if ($Installer) {
  try {
    $session = Invoke-RestMethod -ErrorAction Stop -Method Post "$api/login" -ContentType 'application/json' -Body ($compte | ConvertTo-Json)
  } catch {
    $inscription = $compte + @{ firstname = 'Test'; lastname = 'Gladys'; selector = 'test'; language = 'fr'; birthdate = '1990-01-01'; role = 'admin' }
    $session = Invoke-RestMethod -ErrorAction Stop -Method Post "$api/signup" -ContentType 'application/json' -Body ($inscription | ConvertTo-Json)
  }
  $entetes = @{ Authorization = "Bearer $($session.access_token)" }
  $maisons = Invoke-RestMethod -ErrorAction Stop "$api/house" -Headers $entetes
  if (-not $maisons) {
    $maison = @{ name = 'Maison test'; latitude = 43.6045; longitude = 1.444 }
    Invoke-RestMethod -ErrorAction Stop -Method Post "$api/house" -Headers $entetes -ContentType 'application/json' -Body ($maison | ConvertTo-Json) | Out-Null
  }
  $selecteur = 'ext-dev-carte-des-artisans'
  try {
    Invoke-RestMethod -ErrorAction Stop "$api/external_integration/$selecteur" -Headers $entetes | Out-Null
    Invoke-RestMethod -ErrorAction Stop -Method Post "$api/external_integration/$selecteur/update" -Headers $entetes | Out-Null
    Write-Host 'Intégration mise à jour.'
  } catch {
    Invoke-RestMethod -ErrorAction Stop -Method Post "$api/external_integration" -Headers $entetes -ContentType 'application/json' -Body (@{ docker_image = $image } | ConvertTo-Json) | Out-Null
    Write-Host 'Intégration installée.'
  }
}

Write-Host ''
Write-Host 'Gladys : http://localhost:8800  (compte test@example.com / gladys-test-1234 avec -Installer)'
Write-Host "Image de l'intégration : $image (installation développeur par nom d'image)"
Write-Host "Journaux de l'intégration : docker exec gladys-test docker logs -f gladys-ext-dev-carte-des-artisans"
