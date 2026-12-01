# Publishes a new KusinAI version to the website (GitHub Pages).
#
#   1. Raise the version in pubspec.yaml, e.g.  version: 1.0.1+2
#      The number after + must go up every release: that's what the app compares.
#   2. From the project folder run:
#        powershell -ExecutionPolicy Bypass -File tool\release.ps1 -Notes "What changed"
#
# It builds the APK, copies it into website\downloads, updates website\version.json and the
# size shown on the page, then commits and pushes the website. Phones see "Update available"
# the next time they open the app (GitHub Pages usually takes a minute or two to update).

param(
  [string]$Notes = "Bug fixes and improvements.",
  [switch]$NoPush
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# Version from pubspec.yaml: "version: 1.2.3+4"
$line = Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)\+([0-9]+)' | Select-Object -First 1
if (-not $line) { throw "pubspec.yaml needs a version like 'version: 1.0.1+2'." }
$version = $line.Matches[0].Groups[1].Value
$build = [int]$line.Matches[0].Groups[2].Value

if (-not (Test-Path android\key.properties)) {
  throw "android\key.properties is missing, so the APK would be signed with the debug key and couldn't update the published app. Copy it back from your backup."
}

$current = Get-Content website\version.json -Raw | ConvertFrom-Json
if ($build -le [int]$current.build) {
  throw "Build number $build isn't higher than the published build $($current.build). Raise the number after + in pubspec.yaml."
}

Write-Host "Building KusinAI $version (build $build)..."
flutter build apk --release --dart-define-from-file=env.json
if ($LASTEXITCODE -ne 0) { throw "The APK build failed." }

Copy-Item build\app\outputs\flutter-apk\app-release.apk website\downloads\KusinAI.apk -Force
$mb = [math]::Round((Get-Item website\downloads\KusinAI.apk).Length / 1MB)

$json = [ordered]@{ version = $version; build = $build; notes = $Notes; apk = 'downloads/KusinAI.apk' } | ConvertTo-Json
[IO.File]::WriteAllText("$root\website\version.json", $json + "`n")

$page = Get-Content website\index.html -Raw
$page = $page -replace 'Free APK, \d+ MB', "Free APK, $mb MB"
[IO.File]::WriteAllText("$root\website\index.html", $page)

if ($NoPush) { Write-Host "Website updated locally (not pushed)."; exit 0 }

Set-Location website
git add -A
git commit -m "Release KusinAI $version (build $build)"
git push
if ($LASTEXITCODE -ne 0) { throw "git push failed. Check your GitHub sign-in and try 'git push' in the website folder." }
Write-Host "Released KusinAI $version. The site updates in a minute or two."
