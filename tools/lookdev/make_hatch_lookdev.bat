@echo off
rem Rebuild the capsule wall hatch look-dev set on Windows: the high-poly filleted export (cadkit), then the decimated
rem variants and their baked maps (Blender, headless). Needs uv and Blender 4.5. Set BLENDER to blender.exe if it is
rem not on PATH. Extra arguments go to the bake, for example:  make_hatch_lookdev.bat --keep 0.5,0.05 --edge-radius 0.01
setlocal
cd /d "%~dp0..\.."
if "%BLENDER%"=="" set "BLENDER=blender"
set "HI=.asset_work\lookdev\capsule_wall_hatch\hi"
set "OUT=assets\lookdev\capsule_wall_hatch"
uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py --out "%HI%" || goto :fail
for %%P in (leaf frame) do (
  "%BLENDER%" -b --factory-startup -P tools/lookdev/bake_wear_maps.py -- "%HI%\capsule_wall_hatch_left_%%P_hi.glb" "%OUT%" %* || goto :fail
)
rem The model itself at about 20k triangles (frame and leaf), tessellated from the filleted shapes, baked from the high-poly.
uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py --target 20000 --cap 30000 --out "%OUT%" || goto :fail
for %%P in (leaf frame) do (
  "%BLENDER%" -b --factory-startup -P tools/lookdev/bake_wear_maps.py -- "%HI%\capsule_wall_hatch_left_%%P_hi.glb" "%OUT%" --low "%OUT%\capsule_wall_hatch_left_%%P_t20k.glb" --size 2048 || goto :fail
)
echo Done: %OUT%. Open assets/lookdev/lookdev_hatch.tscn in Godot.
exit /b 0
:fail
echo Failed; see the output above.
exit /b 1
