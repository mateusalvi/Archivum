@echo off
setlocal enabledelayedexpansion

cd /d "%~dp0"

for /f "usebackq delims=" %%V in (`powershell -NoProfile -Command "$m = Select-String -Path 'Archivum.toc' -Pattern '^##\s*Version:\s*(.+)$'; if ($m) { $m.Matches[0].Groups[1].Value.Trim() }"`) do set "VERSION=%%V"
if "%VERSION%"=="" (
  echo [ERROR] Could not read Version from Archivum.toc
  exit /b 1
)

echo === Archivum Release Build (v%VERSION%) ===

set "LUACHECK=luacheck"
where luacheck >nul 2>&1
if errorlevel 1 (
  if exist "%APPDATA%\luarocks\bin\luacheck.bat" (
    set "LUACHECK=%APPDATA%\luarocks\bin\luacheck.bat"
  ) else (
    echo [ERROR] luacheck not found on PATH or in %%APPDATA%%\luarocks\bin\luacheck.bat
    exit /b 1
  )
)

echo [1/3] Running luacheck...
call "%LUACHECK%" .
if errorlevel 1 (
  echo [ERROR] luacheck failed.
  exit /b 1
)

where luajit >nul 2>&1
if errorlevel 1 (
  echo [WARN] luajit not found on PATH; skipping smoke_test.lua
) else (
  echo [2/3] Running smoke tests...
  luajit tests\smoke_test.lua .
  if errorlevel 1 (
    echo [ERROR] smoke_test.lua failed.
    exit /b 1
  )
)

echo [3/3] Packaging dist\Archivum-%VERSION%.zip...
set "STAGE=%TEMP%\Archivum-release-%VERSION%"
if exist "%STAGE%" rmdir /s /q "%STAGE%"
mkdir "%STAGE%\Archivum"
if not exist "dist" mkdir "dist"

robocopy "." "%STAGE%\Archivum" /E /XD gitignore .git tests ForeverCodex-handoff dist /XF .luacheckrc release.bat HANDOFF.md REDDIT_POST.md CURSEFORGE.md *.zip *.xcf *_Old.tga >nul
if errorlevel 8 (
  echo [ERROR] robocopy failed while staging Archivum.
  exit /b 1
)

if not exist "..\Archivum_Cache" (
  echo [ERROR] Sibling folder ..\Archivum_Cache not found.
  exit /b 1
)
robocopy "..\Archivum_Cache" "%STAGE%\Archivum_Cache" /E /XD .git >nul
if errorlevel 8 (
  echo [ERROR] robocopy failed while staging Archivum_Cache.
  exit /b 1
)

set "OUTZIP=%CD%\dist\Archivum-%VERSION%.zip"
if exist "%OUTZIP%" del /f /q "%OUTZIP%"
powershell -NoProfile -Command "Compress-Archive -Path '%STAGE%\*' -DestinationPath '%OUTZIP%' -Force"
if errorlevel 1 (
  echo [ERROR] Failed to create zip archive.
  exit /b 1
)

rmdir /s /q "%STAGE%"
echo.
echo [OK] Created %OUTZIP%
endlocal
