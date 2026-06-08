param(
  [Parameter(Mandatory = $true)]
  [string]$VideoPath,

  [Parameter(Mandatory = $true)]
  [string]$SkeletonPath,

  [Parameter(Mandatory = $false)]
  [string]$OutputPath = "build\template_packages\front_flip_seed.gmtp"
)

$ErrorActionPreference = "Stop"

$resolvedVideo = Resolve-Path -LiteralPath $VideoPath
$resolvedSkeleton = Resolve-Path -LiteralPath $SkeletonPath
$outputFullPath = Join-Path (Get-Location) $OutputPath
$outputDir = Split-Path -Parent $outputFullPath
$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("gmtp_" + [System.Guid]::NewGuid().ToString("N"))

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $tempDir "video") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $tempDir "skeleton") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $tempDir "knowledge") | Out-Null

$videoName = Split-Path -Leaf $resolvedVideo
Copy-Item -LiteralPath $resolvedVideo -Destination (Join-Path $tempDir "video\$videoName")
Copy-Item -LiteralPath $resolvedSkeleton -Destination (Join-Path $tempDir "skeleton\sequence.json")

$manifest = [ordered]@{
  id = "front_flip_seed"
  name = "Front Flip Companion Template Seed"
  actionType = "front_flip"
  version = 1
  sampleRate = 15
  createdAt = (Get-Date).ToUniversalTime().ToString("o")
  videoFileName = "video/$videoName"
  skeletonFileName = "skeleton/sequence.json"
  knowledgeBaseFileName = "knowledge/knowledge_base.json"
  captureNotes = @(
    "This package validates the template package structure.",
    "If the skeleton sequence is a temporary JSON file, recapture a real front flip sequence in the app before using it for scoring."
  )
}
$manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tempDir "manifest.json") -Encoding UTF8

$knowledge = [ordered]@{
  actionType = "front_flip"
  summary = "Companion-level front flip coaching knowledge base."
  issues = @(
    [ordered]@{
      id = "runup_tempo_unstable"
      title = "Run-up tempo is unstable"
      whenDetected = "Tempo subscore is below 70."
      coachingCue = "Keep the last two steps continuous and avoid sudden deceleration."
      drills = @("Four sets of 10m progressive run-up", "Three sets of last-two-step rhythm cues")
    },
    [ordered]@{
      id = "arm_swing_low"
      title = "Arm swing range is too low"
      whenDetected = "Arm swing subscore is below 70."
      coachingCue = "Swing from the shoulders and let the arms drive the rhythm."
      drills = @("Three sets of large standing arm swings", "Eight 3-step run-up arm-swing holds")
    }
  )
}
$knowledge | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $tempDir "knowledge\knowledge_base.json") -Encoding UTF8

if (Test-Path -LiteralPath $outputFullPath) {
  Remove-Item -LiteralPath $outputFullPath -Force
}

$zipPath = "$outputFullPath.zip"
if (Test-Path -LiteralPath $zipPath) {
  Remove-Item -LiteralPath $zipPath -Force
}

Compress-Archive -Path (Join-Path $tempDir "*") -DestinationPath $zipPath -Force
Move-Item -LiteralPath $zipPath -Destination $outputFullPath -Force
Remove-Item -LiteralPath $tempDir -Recurse -Force

Write-Host "Created template package: $outputFullPath"
