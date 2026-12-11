param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^v[0-9]+\.[0-9]+\.[0-9]+$')]
    [string]$Version
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Set-Location $repo

function Run-Git([string[]]$Arguments) {
    $result = & git @Arguments
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed" }
    return $result
}

$remote = (Run-Git -Arguments @('remote', 'get-url', 'origin')).Trim()
if ($remote -ne 'https://gitlab.com/xAstroBoy/Quest-Home-Editor.git') {
    throw "Unexpected origin: $remote"
}
if ((Run-Git -Arguments @('branch', '--show-current')).Trim() -ne 'master') {
    throw 'Run this from the master branch.'
}
if (Run-Git -Arguments @('status', '--porcelain')) { throw 'Commit or remove working-tree changes before releasing.' }

$token = $env:GITLAB_TOKEN
if (!$token) { $token = $env:GLAB_TOKEN }

$projectPath = [uri]::EscapeDataString('xAstroBoy/Quest-Home-Editor')
$api = "https://gitlab.com/api/v4/projects/$projectPath"
$headers = @{}
if ($token) { $headers['PRIVATE-TOKEN'] = $token }
try {
    $project = Invoke-RestMethod -Uri $api -Headers $headers -Method Get
} catch {
    throw 'GitLab could not expose the project API. Make the project and its CI/CD pipelines publicly visible, or set an api-scoped GITLAB_TOKEN.'
}
if ($project.path_with_namespace -ne 'xAstroBoy/Quest-Home-Editor') {
    throw "Unexpected project: $($project.path_with_namespace)"
}

if ($project.visibility -ne 'public') {
    if (!$token) { throw 'Make the project public in GitLab Settings > General > Visibility before releasing.' }
    $project = Invoke-RestMethod -Uri $api -Headers $headers -Method Put -Body @{ visibility = 'public' }
    if ($project.visibility -ne 'public') { throw 'GitLab did not make the project public.' }
    Write-Host 'Project visibility: public'
}

Run-Git -Arguments @('fetch', 'origin', 'master', '--tags') | Out-Null
$head = (Run-Git -Arguments @('rev-parse', 'HEAD')).Trim()
$upstream = (Run-Git -Arguments @('rev-parse', 'origin/master')).Trim()
if ($head -ne $upstream) { throw 'Local master and GitLab master differ. Sync before releasing.' }

$appVersion = Select-String -Path 'QuestHomeEditor/src/core/config.h' -Pattern 's_version = "([0-9]+\.[0-9]+\.[0-9]+)"' |
    Select-Object -First 1
if (!$appVersion -or "v$($appVersion.Matches[0].Groups[1].Value)" -ne $Version) {
    throw 'The requested tag must match AppConfig::s_version.'
}

$remoteTag = & git ls-remote origin "refs/tags/$Version^{}"
if ($LASTEXITCODE -ne 0) { throw 'Could not read the GitLab tag.' }
if ($remoteTag) {
    $releaseSha = ($remoteTag -split '\s+')[0]
} else {
    $localTag = & git rev-parse -q --verify "refs/tags/$Version^{}" 2>$null
    if ($LASTEXITCODE -eq 0) {
        if ($localTag.Trim() -ne $head) { throw "$Version already points to a different commit." }
    } else {
        Run-Git -Arguments @('tag', '-a', $Version, '-m', "Quest Home Editor $Version") | Out-Null
    }
    Run-Git -Arguments @('push', 'origin', $Version) | Out-Null
    $releaseSha = $head
}

$deadline = (Get-Date).AddMinutes(90)
$pipeline = $null
while ((Get-Date) -lt $deadline) {
    $ref = [uri]::EscapeDataString($Version)
    $pipelines = Invoke-RestMethod -Uri "$api/pipelines?ref=$ref&per_page=20" -Headers $headers
    $pipeline = $pipelines | Where-Object { $_.sha -eq $releaseSha } | Select-Object -First 1
    if ($pipeline) {
        Write-Host "GitLab pipeline $($pipeline.id): $($pipeline.status)"
        if ($pipeline.status -eq 'success') { break }
        $jobs = Invoke-RestMethod -Uri "$api/pipelines/$($pipeline.id)/jobs?per_page=100" -Headers $headers
        $noRunner = @($jobs | Where-Object {
            $_.PSObject.Properties['failure_reason'] -and $_.failure_reason -eq 'no_matching_runner'
        })
        if ($noRunner.Count) {
            throw "No matching GitLab runner for: $($noRunner.name -join ', '). Enable eligible hosted runners or register matching project runners. $($pipeline.web_url)"
        }
        if ($pipeline.status -in @('failed', 'canceled', 'skipped', 'manual')) {
            throw "Pipeline did not complete successfully: $($pipeline.web_url)"
        }
    }
    Start-Sleep -Seconds 20
}
if (!$pipeline -or $pipeline.status -ne 'success') { throw 'Timed out waiting for all four platform builds and release publishing.' }

$release = Invoke-RestMethod -Uri "$api/releases/$([uri]::EscapeDataString($Version))" -Headers $headers
$expected = @(
    'Quest-Home-Editor-windows-x64.exe', 'Quest-Home-Editor-windows-x64.zip',
    'Quest-Home-Editor-linux-x64', 'Quest-Home-Editor-linux-x64.tar.gz',
    'Quest-Home-Editor-linux-x64.AppImage', 'Quest-Home-Editor-macos-arm64.dmg',
    'Quest-Home-Editor-macos-x64.dmg'
)
$names = @($release.assets.links | ForEach-Object { $_.name })
$missing = @($expected | Where-Object { $_ -notin $names })
if ($missing.Count) { throw "Release is missing assets: $($missing -join ', ')" }
Write-Host "Public release ready: https://gitlab.com/xAstroBoy/Quest-Home-Editor/-/releases/$Version"
