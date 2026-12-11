$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

choco install ninja -y --no-progress
if ($LASTEXITCODE -ne 0) { throw 'Ninja installation failed' }

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (!(Test-Path $vswhere)) { throw 'Visual Studio Build Tools not found' }
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC C++ tools not found' }
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
if (!(Test-Path $vcvars)) { throw 'vcvars64.bat not found' }

# vcvars64 sets environment variables in cmd.exe, so configure/build/test in that shell.
$commands = @(
    "call `"$vcvars`"",
    'cmake -S QuestHomeEditor -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DHSR_HAVE_PHYSX=ON -DHSR_AVX2=OFF',
    'cmake --build build --parallel',
    'ctest --test-dir build -C Release --output-on-failure --no-tests=ignore'
) -join ' && '
$cmdFile = Join-Path $env:CI_PROJECT_DIR 'ci-build.cmd'
Set-Content -LiteralPath $cmdFile -Value "@echo off`r`n$commands`r`n" -Encoding Ascii
& cmd.exe /d /c $cmdFile
if ($LASTEXITCODE -ne 0) { throw 'Windows configure, build, or tests failed' }

foreach ($file in @('build/Quest Home Editor.exe', 'build/hsl_cook.exe')) {
    $bytes = [System.IO.File]::ReadAllBytes((Resolve-Path $file))
    if (![System.Text.Encoding]::ASCII.GetString($bytes).Contains('PxTriangleMesh')) {
        throw "PhysX is missing from $file"
    }
}

New-Item -ItemType Directory -Force dist, pkg/fonts | Out-Null
Copy-Item 'build/Quest Home Editor.exe' dist/Quest-Home-Editor-windows-x64.exe
Copy-Item 'build/Quest Home Editor.exe', 'build/hsl_cook.exe' pkg/
Copy-Item QuestHomeEditor/third_party/fonts/* pkg/fonts/
Compress-Archive -Path pkg/* -DestinationPath dist/Quest-Home-Editor-windows-x64.zip -Force
