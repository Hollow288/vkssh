param([switch]$RunnerOnly)
$ErrorActionPreference="Stop"
$root=Split-Path -Parent $PSScriptRoot
Set-Location $root
$dir=Join-Path $root "build\desktop"
$engine=Join-Path $env:FLUTTER_ROOT "bin\cache\artifacts\engine"
$api=Join-Path $engine "windows-x64-release"
$cpp=Join-Path $engine "windows-x64\cpp_client_wrapper"
New-Item -ItemType Directory -Force "$dir\data" | Out-Null
if(!$RunnerOnly){
 cargo build --manifest-path core/Cargo.toml --release
 if($LASTEXITCODE){throw "Cargo build failed"}
 flutter.bat assemble --output=build/desktop/data -dTargetPlatform=windows-x64 -dBuildMode=release '-dTargetFile=lib/main.dart' -dTreeShakeIcons=false release_bundle_windows-x64_assets windows_aot_bundle
 if($LASTEXITCODE){throw 'Flutter assembly failed'}
 Copy-Item -LiteralPath "$dir\data\windows\app.so" -Destination "$dir\data\app.so"
}
Copy-Item -LiteralPath "$api\flutter_windows.dll" -Destination $dir
Copy-Item -LiteralPath "$engine\windows-x64\icudtl.dat" -Destination "$dir\data"
$target=if($env:CARGO_TARGET_DIR){$env:CARGO_TARGET_DIR}else{"core\target"}
Copy-Item -LiteralPath "$target\release\deskcore.dll" -Destination $dir
$src=@(Get-ChildItem "$cpp\*.cc","windows\runner\*.cpp","windows\flutter\generated_plugin_registrant.cc" | Where-Object Name -ne "engine_method_result.cc" | ForEach-Object FullName)
$resources=@()
if(Test-Path "windows\runner\resources\app_icon.ico"){
 windres -DVKSSH_MINGW -Iwindows/runner windows/runner/Runner.rc -o build/appicon.o
 if($LASTEXITCODE){throw 'Windows resource build failed'}
 if(!$LASTEXITCODE){$resources+=@('build/appicon.o')}
}
clang++ -include iterator -std=c++17 -municode -mwindows -DUNICODE -D_UNICODE -DNOMINMAX -Iwindows "-I$api" "-I$cpp\include" -O2 -static -o "$dir\vkssh.exe" @src @resources "$api\flutter_windows.dll.lib" -ldwmapi -lole32 -lshell32 -ladvapi32 -luser32 -lgdi32 -lcomdlg32 -lcomctl32 -luuid
if($LASTEXITCODE){throw 'Windows runner build failed'}
