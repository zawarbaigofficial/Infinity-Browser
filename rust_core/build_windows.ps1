# Build rust_core for Windows desktop and copy the DLL next to the app.
#
# Requirements:
#   rustup target add x86_64-pc-windows-msvc
#   Visual Studio Build Tools (MSVC linker)
#
# Usage: ./build_windows.ps1
$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$OutDir = Join-Path $Root "..\build\windows\x64\runner\Release"
$Dll = Join-Path $Root "target\x86_64-pc-windows-msvc\release\rust_core.dll"

cargo build --manifest-path (Join-Path $Root "Cargo.toml") `
  --target x86_64-pc-windows-msvc --release

if (-not (Test-Path $Dll)) {
  throw "Build finished but $Dll was not found."
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Copy-Item $Dll (Join-Path $OutDir "rust_core.dll") -Force
Write-Host "Copied rust_core.dll to $OutDir"
