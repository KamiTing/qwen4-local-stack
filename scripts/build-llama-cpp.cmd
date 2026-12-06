@echo off
setlocal enabledelayedexpansion
rem Build patched llama.cpp (commit 2ed8d09 + patches\llama-cpp-qwen4-loop.patch) with CUDA support.
rem Optional env vars: LLAMA_CPP_DIR, CUDA_ARCH (default: 120 for RTX 50xx; use 89 for RTX 40xx, 86 for RTX 30xx).

set "REPO_ROOT=%~dp0.."
if "%LLAMA_CPP_DIR%"=="" set "LLAMA_CPP_DIR=%REPO_ROOT%\third_party\llama.cpp"
if "%CUDA_ARCH%"=="" set "CUDA_ARCH=120"

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" (
  for /f "usebackq tokens=*" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS_DIR=%%i"
)
if defined VS_DIR (
  call "%VS_DIR%\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
) else (
  echo [WARN] Visual Studio Build Tools not auto-detected via vswhere; assuming compiler is already in PATH.
)

if not exist "%LLAMA_CPP_DIR%\.git" (
  echo [1/3] Cloning ggml-org/llama.cpp at commit 2ed8d09...
  git clone https://github.com/ggml-org/llama.cpp.git "%LLAMA_CPP_DIR%" || exit /b 1
  pushd "%LLAMA_CPP_DIR%"
  git checkout 2ed8d09 || exit /b 1
  echo [2/3] Applying patches\llama-cpp-qwen4-loop.patch...
  git apply "%REPO_ROOT%\patches\llama-cpp-qwen4-loop.patch" || exit /b 1
  popd
)

echo [3/3] Building llama-server, llama-quantize, llama-cli (CUDA_ARCH=%CUDA_ARCH%)...
pushd "%LLAMA_CPP_DIR%"
if not exist build\CMakeCache.txt (
  cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=%CUDA_ARCH% -DLLAMA_CURL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF || exit /b 1
)
cmake --build build --config Release -j %NUMBER_OF_PROCESSORS% --target llama-server llama-quantize llama-cli llama-bench || exit /b 1
popd
echo BUILD_OK: %LLAMA_CPP_DIR%\build\bin\llama-server.exe
