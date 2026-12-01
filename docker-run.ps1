# docker-run.ps1 – Workshop-Sandbox holen (beim ersten Mal) und opencode darin starten (Windows).
#   .\docker-run.ps1            opencode im Container
#   .\docker-run.ps1 bash       Shell im Container (zum Prüfen)
#   .\docker-run.ps1 --build    Image lokal aus dem Dockerfile bauen statt von ghcr.io laden
# Sichtbar ist nur dieser Ordner (/work). OpenCode und Emulator laufen im selben Compose-Netz;
# OpenCode selbst erhält weder Docker-CLI noch Docker-Socket. Infomaniak-Zugang steckt im Workshop-Image.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$Image = "ghcr.io/gplug-ch/ki-workshop:workshop"
$Base = "ghcr.io/gplug-ch/ki-workshop:base"

$rest = @($args)
if ($rest.Count -gt 0 -and $rest[0] -eq "--build") {
  $rest = @($rest | Select-Object -Skip 1)
  docker build -t $Image --build-arg WORKSHOP_VERSION="$((Get-Content VERSION).Trim())" .
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} elseif (-not (docker images -q $Image)) {
  # docker images -q statt image inspect: kein stderr, sonst bricht PowerShell 5.1 mit "Stop" ab
  # stderr von docker pull über cmd verwerfen, aus demselben Grund
  cmd /c "docker pull $Image 2>nul"
  if ($LASTEXITCODE -ne 0) {
    # Kein Workshop-Image (Workshop-Tag vorbei oder noch nicht): Basis-Image ohne Zugang
    if (-not (docker images -q $Base)) {
      docker pull $Base
      if ($LASTEXITCODE -ne 0) {
        Write-Error "Image nicht ladbar: .\docker-run.ps1 --build baut es lokal"
        exit $LASTEXITCODE
      }
    }
    $Image = $Base
    if (-not $env:INFOMANIAK_API_KEY) {
      Write-Host "HINWEIS: Basis-Image ohne Infomaniak-Zugang, eigenen setzen: WINDOWS_POWERSHELL.md"
    }
  }
}

# Eigene Werte nur durchreichen, wenn gesetzt: leeres -e würde die Werte aus dem Image löschen
$envArgs = @()
foreach ($name in "INFOMANIAK_PRODUCT_ID", "INFOMANIAK_API_KEY", "GPLUG") {
  if ([Environment]::GetEnvironmentVariable($name)) { $envArgs += "-e", $name }
}

docker volume create gplug-workshop-data | Out-Null
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$oldImage = $env:OPENCODE_IMAGE
$env:OPENCODE_IMAGE = $Image
$composeArgs = @("run", "--rm") + $envArgs + @("opencode") + $rest
try {
  docker compose build opencode
  $exitCode = $LASTEXITCODE
  if ($exitCode -eq 0) {
    docker compose up -d emulator
    $exitCode = $LASTEXITCODE
  }
  if ($exitCode -eq 0) {
    docker compose @composeArgs
    $exitCode = $LASTEXITCODE
  }
} finally {
  if ($null -eq $oldImage) { Remove-Item Env:OPENCODE_IMAGE -ErrorAction SilentlyContinue }
  else { $env:OPENCODE_IMAGE = $oldImage }
}
exit $exitCode
