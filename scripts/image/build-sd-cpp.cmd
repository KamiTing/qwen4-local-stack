@echo off
setlocal enabledelayedexpansion
rem Build stable-diffusion.cpp (commit 825c96f) with CUDA support for optional local image generation.
rem Optional env vars: SD_CPP_DIR, CUDA_ARCH (default: 120 for RTX 50xx; use 89 for RTX 40xx, 86 for RTX 30xx).

set "REPO_ROOT=%~dp0..\.."
if "%SD_CPP_DIR%"=="" set "SD_CPP_DIR=%REPO_ROOT%\third_party\stable-diffusion.cpp"
if "%CUDA_ARCH%"=="" set "CUDA_ARCH=120"

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" (
  for /f "usebackq tokens=*" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS_DIR=%%i"
)
if defined VS_DIR (
  call "%VS_DIR%\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
)

if not exist "%SD_CPP_DIR%\.git" (
  git clone --recursive https://github.com/leejet/stable-diffusion.cpp.git "%SD_CPP_DIR%" || exit /b 1
  pushd "%SD_CPP_DIR%"
  git checkout 825c96f || exit /b 1
  git submodule update --init --recursive || exit /b 1
  popd
)

pushd "%SD_CPP_DIR%"
if not exist build\CMakeCache.txt (
  cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DSD_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=%CUDA_ARCH% || exit /b 1
)
cmake --build build --config Release -j %NUMBER_OF_PROCESSORS% || exit /b 1
popd
echo SD_BUILD_OK: %SD_CPP_DIR%\build\bin\sd-cli.exe
