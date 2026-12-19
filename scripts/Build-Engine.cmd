@echo off
setlocal
rem Run after applying the pinned LangFix patch in a clean Basalt v0.9.0 source tree.
if "%~1"=="" exit /b 2
if not exist "%~1\include\basalt\models\qwen4exp\kernels\langfix.hpp" exit /b 3
if defined VSCMD_VER goto toolcheck
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" exit /b 4
for /f "usebackq tokens=*" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "STACK_VS=%%i"
if not defined STACK_VS exit /b 5
call "%STACK_VS%\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 6
:toolcheck
where cl.exe || exit /b 7
where nvcc.exe || exit /b 8
where cmake.exe || exit /b 9
where ninja.exe || exit /b 10
pushd "%~f1" || exit /b 11
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_TRY_COMPILE_CONFIGURATION=Release -DBUILD_TESTING=OFF -DCMAKE_CUDA_ARCHITECTURES=120 -DBASALT_MODELS=qwen4exp || exit /b 12
cmake --build build --target basalt basalt-vision --parallel 2 || exit /b 13
if not exist bin\basalt-vision.exe exit /b 14
if not exist bin\basalt.exe exit /b 14
bin\basalt.exe --version || exit /b 15
popd
exit /b 0
