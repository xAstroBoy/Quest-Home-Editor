@echo off
setlocal
if "%~1"=="" (
  echo Usage: release-gitlab.bat vMAJOR.MINOR.PATCH
  echo Public projects use Git credentials and public GitLab API access.
  exit /b 2
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0QuestHomeEditor\scripts\release_gitlab.ps1" -Version "%~1"
exit /b %ERRORLEVEL%
