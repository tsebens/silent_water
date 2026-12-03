@echo off
rem Rebuild the capsule wall hatch look-dev model in the asset layout (assets/palette/README.md) on Windows: the
rem filleted high-poly (git-ignored, .asset_work\), the game model at about 20k triangles, and its baked maps in maps\.
rem Needs uv and Blender 4.5. Set BLENDER to blender.exe if it is not on PATH. Extra arguments go to the bake, for
rem example:  make_hatch_lookdev.bat --edge-radius 0.012 --crease-cut 5. The materials\ folder is never touched.
setlocal
cd /d "%~dp0..\.."
if "%BLENDER%"=="" set "BLENDER=blender"
set "HI=.asset_work\lookdev\capsule_wall_hatch\hi"
set "OUT=assets\palette\lookdev\capsule_wall_hatch"
uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py --out "%HI%" || goto :fail
uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py --target 20000 --cap 30000 --out "%OUT%" || goto :fail
for %%P in (leaf frame) do (
  "%BLENDER%" -b --factory-startup -P tools/lookdev/bake_wear_maps.py -- "%HI%\capsule_wall_hatch_left_%%P_hi.glb" "%OUT%" --low "%OUT%\capsule_wall_hatch_left_%%P.glb" %* || goto :fail
)
echo Done: %OUT%. Open assets/palette/lookdev/capsule_wall_hatch_lookdev.tscn in Godot.
exit /b 0
:fail
echo Failed; see the output above.
exit /b 1
