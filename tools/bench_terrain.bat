@echo off
rem Frame-time benchmark for the terrain's stochastic tiling (#1705, PR #1714).
rem Runs sediment and mud, tiling on and off, from 20 m at 1920x1080 with vsync off,
rem and writes everything to bench_terrain_results.txt in the repository root.
rem
rem Usage: double-click, or from a command prompt:   tools\bench_terrain.bat
rem Set GODOT below (or as an environment variable) to your Godot 4.7.2 binary.
rem Use the *_console.exe build: the plain .exe prints nothing to the log.

setlocal
if "%GODOT%"=="" set "GODOT=Godot_v4.7.2-stable_win64_console.exe"
set FRAMES=300
set HEIGHT=20
set SIZE=1920x1080

cd /d "%~dp0.."
set "RESULTS=%CD%\bench_terrain_results.txt"
set "FULL=%CD%\bench_terrain_full.log"
set "SHOT=%TEMP%\silent_water_bench.png"

where "%GODOT%" >nul 2>&1
if errorlevel 1 if not exist "%GODOT%" (
  echo Godot not found: "%GODOT%"
  echo Edit the GODOT line at the top of this file, or run:  set GODOT=C:\path\to\Godot_v4.7.2-stable_win64_console.exe
  pause
  exit /b 1
)

echo Benchmark run %DATE% %TIME% > "%FULL%"
echo Importing the project (the first run after a checkout can take a minute)...
"%GODOT%" --headless --path . --import --quit >> "%FULL%" 2>&1

for %%K in (sediment mud) do (
  for %%T in (on off) do (
    echo Running terrain_%%K, tiling %%T...
    echo ===== terrain_%%K tiling %%T ===== >> "%FULL%"
    "%GODOT%" --disable-vsync --path . --resolution %SIZE% res://tests/terrain_shot.tscn -- terrain_%%K --height %HEIGHT% --tiling %%T --bench %FRAMES% --size %SIZE% --out "%SHOT%" >> "%FULL%" 2>&1
  )
)

echo Silent Water terrain tiling benchmark (height %HEIGHT% m, %SIZE%, %FRAMES% frames, vsync off) > "%RESULTS%"
findstr /L /C:"renderer:" /C:"frame time" /C:"=====" /C:"SCRIPT ERROR" /C:"ERROR:" "%FULL%" >> "%RESULTS%"

echo.
type "%RESULTS%"
echo.
echo Results saved to %RESULTS% (full log: %FULL%). Paste the results file into the chat.
pause
