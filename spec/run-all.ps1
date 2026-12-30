# Ejecuta la suite de conformidad de todos los implementaciones nativas por lenguaje (packages/<lenguaje>).
# Uso:  powershell -ExecutionPolicy Bypass -File spec\run-all.ps1
# Los toolchains que falten se omiten con SKIP (no fallan) y se continua con
# el resto; solo un fallo real de un toolchain presente acumula FAIL en el
# resumen y termina con codigo 1.
# La raiz del repo se ancla en $PSScriptRoot (spec\run-all.ps1 -> raiz).

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
$failed = @()
$passed = @()

$toolchains = Join-Path $env:TEMP 'opencode\toolchains'
if (-not (Test-Path $toolchains)) { $toolchains = Join-Path $env:LOCALAPPDATA 'Temp\opencode\toolchains' }
$zig = Join-Path $toolchains 'zig-x86_64-windows-0.17.1\zig.exe'
$kotlinc = Join-Path $toolchains 'kotlinc\bin\kotlinc.bat'
$kotlinStdlib = Join-Path $toolchains 'kotlinc\lib\kotlin-stdlib.jar'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$javaTool = (Get-Command java -ErrorAction SilentlyContinue).Source
$javacTool = (Get-Command javac -ErrorAction SilentlyContinue).Source
$pythonExe = (Get-Command python -ErrorAction SilentlyContinue).Source
$cargoExe = (Get-Command cargo -ErrorAction SilentlyContinue).Source
$clangExe = (Get-Command clang -ErrorAction SilentlyContinue).Source
$clangxxExe = (Get-Command clang++ -ErrorAction SilentlyContinue).Source
$llvmArExe = (Get-Command llvm-ar -ErrorAction SilentlyContinue).Source

function Report($name, $code) {
  if ($code -eq 0) {
    Write-Host ("PASS  " + $name) -ForegroundColor Green
    $script:passed += $name
  } else {
    Write-Host ("FAIL  " + $name + " (exit " + $code + ")") -ForegroundColor Red
    $script:failed += $name
  }
}

Write-Host "`n=== python (referencia) ===" -ForegroundColor Cyan
if ($pythonExe) {
  Push-Location packages\python
  & $pythonExe -m unittest discover -s tests -t . -p "test_*.py"
  Report 'python' $LASTEXITCODE
  Pop-Location
} else {
  Write-Host 'SKIP  python (toolchain python no encontrado)' -ForegroundColor Yellow
}

# js: el adaptador JS ya no vive en este arbol; la integracion TypeScript es
# la libreria principal en packages\typescript (fuera de esta suite).

Write-Host "`n=== rust ===" -ForegroundColor Cyan
if ($cargoExe -and $clangExe) {
  & $cargoExe test --offline --manifest-path packages/rust/Cargo.toml *> $null
  Report 'rust tests' $LASTEXITCODE
  & $cargoExe build --release --offline --manifest-path packages/rust/Cargo.toml *> $null
  Report 'rust build' $LASTEXITCODE
  & $clangExe -O2 -I spec/include packages/rust/test/consumer.c packages/rust/target/release/isthatanai.lib -lUser32 -lKernel32 -lAdvapi32 -lWs2_32 -lbcrypt -lntdll -lUserenv -o packages/rust/target/consumer.exe
  Report 'rust consumer build' $LASTEXITCODE
  & .\packages\rust\target\consumer.exe | Out-Null
  Report 'rust consumer' $LASTEXITCODE
} else {
  Write-Host 'SKIP  rust (toolchain cargo/clang no encontrado)' -ForegroundColor Yellow
}

Write-Host "`n=== cpp ===" -ForegroundColor Cyan
if ($clangxxExe -and $clangExe -and $llvmArExe) {
  & $clangxxExe -std=c++20 -O2 -Wall -Wextra -I packages/cpp/include packages/cpp/src/isthatanai.cpp packages/cpp/test/conformance.cpp -o packages/cpp/conformance.exe
  Report 'cpp conformance build' $LASTEXITCODE
  & .\packages\cpp\conformance.exe | Out-Null
  Report 'cpp conformance' $LASTEXITCODE
  & $clangxxExe -std=c++20 -O2 -Wall -Wextra -I packages/cpp/include packages/cpp/src/isthatanai.cpp packages/cpp/src/capi.cpp packages/cpp/test/capi_test.cpp -o packages/cpp/capi_test.exe
  Report 'cpp capi build' $LASTEXITCODE
  & .\packages\cpp\capi_test.exe | Out-Null
  Report 'cpp capi' $LASTEXITCODE
  New-Item -ItemType Directory -Force -Path packages/cpp/build | Out-Null
  & $clangxxExe -std=c++20 -O2 -I packages/cpp/include -c packages/cpp/src/isthatanai.cpp -o packages/cpp/build/isthatanai.obj
  & $clangxxExe -std=c++20 -O2 -I packages/cpp/include -c packages/cpp/src/capi.cpp -o packages/cpp/build/capi.obj
  & $llvmArExe rcs packages/cpp/build/isthatanai_static.lib packages/cpp/build/isthatanai.obj packages/cpp/build/capi.obj
  & $clangExe -O2 -I spec/include packages/cpp/test/consumer.c packages/cpp/build/isthatanai_static.lib -o packages/cpp/consumer.exe
  Report 'cpp consumer build' $LASTEXITCODE
  & .\packages\cpp\consumer.exe | Out-Null
  Report 'cpp consumer' $LASTEXITCODE
} else {
  Write-Host 'SKIP  cpp (toolchain clang++/clang/llvm-ar no encontrado)' -ForegroundColor Yellow
}

Write-Host "`n=== csharp ===" -ForegroundColor Cyan
if (Test-Path $csc) {
  & $csc /nologo /langversion:5 /optimize+ /target:library /out:packages\csharp\IsThatAnAi.dll packages\csharp\IsThatAnAi\Detector.cs
  Report 'csharp library' $LASTEXITCODE
  & $csc /nologo /langversion:5 /optimize+ /out:packages\csharp\conformance.exe /r:packages\csharp\IsThatAnAi.dll packages\csharp\Tests\Program.cs
  Report 'csharp tests build' $LASTEXITCODE
  & .\packages\csharp\conformance.exe | Out-Null
  Report 'csharp tests' $LASTEXITCODE
  & $csc /nologo /langversion:5 /optimize+ /out:packages\csharp\consumer.exe /r:packages\csharp\IsThatAnAi.dll packages\csharp\Consumer\Program.cs
  Report 'csharp consumer build' $LASTEXITCODE
  & .\packages\csharp\consumer.exe | Out-Null
  Report 'csharp consumer' $LASTEXITCODE
} else {
  Write-Host 'SKIP  csharp (csc no encontrado)' -ForegroundColor Yellow
}

Write-Host "`n=== kotlin ===" -ForegroundColor Cyan
if ((Test-Path $kotlinc) -and (Test-Path $kotlinStdlib) -and $javaTool -and $javacTool) {
  & $kotlinc -d packages\kotlin\build\isthatanai.jar packages\kotlin\src\main\kotlin\isthatanai\Detector.kt
  Report 'kotlin library' $LASTEXITCODE
  & $kotlinc -cp packages\kotlin\build\isthatanai.jar -d packages\kotlin\build\conformance.jar packages\kotlin\src\test\kotlin\Main.kt
  Report 'kotlin tests build' $LASTEXITCODE
  & $javaTool "-Dstdout.encoding=UTF-8" -cp "packages\kotlin\build\isthatanai.jar;packages\kotlin\build\conformance.jar;$kotlinStdlib" isthatanai.conformance.MainKt | Out-Null
  Report 'kotlin tests' $LASTEXITCODE
  & $javacTool -cp packages\kotlin\build\isthatanai.jar -d packages\kotlin\build\consumer packages\kotlin\consumer\Consumer.java
  Report 'kotlin consumer build' $LASTEXITCODE
  & $javaTool "-Dstdout.encoding=UTF-8" -cp "packages\kotlin\build\isthatanai.jar;packages\kotlin\build\consumer;$kotlinStdlib" Consumer | Out-Null
  Report 'kotlin consumer' $LASTEXITCODE
} else {
  Write-Host 'SKIP  kotlin (toolchain kotlinc/java/javac no encontrado)' -ForegroundColor Yellow
}

Write-Host "`n=== zig ===" -ForegroundColor Cyan
if (Test-Path $zig) {
  & $zig test packages\zig\src\isthatanai.zig
  Report 'zig tests' $LASTEXITCODE
  & $zig build-lib -O ReleaseFast "-femit-bin=packages\zig\build\isthatanai.lib" packages\zig\src\abi.zig
  Report 'zig library' $LASTEXITCODE
  & $zig cc -O2 -I spec\include packages\zig\test\consumer.c packages\zig\build\isthatanai.lib -o packages\zig\build\consumer.exe
  Report 'zig consumer build' $LASTEXITCODE
  & .\packages\zig\build\consumer.exe | Out-Null
  Report 'zig consumer' $LASTEXITCODE
} else {
  Write-Host 'SKIP  zig (toolchain no encontrado)' -ForegroundColor Yellow
}

Write-Host "`n=== swift ===" -ForegroundColor Cyan
$swiftExe = (Get-Command swift -ErrorAction SilentlyContinue).Source
if (-not $swiftExe) {
  $candidate = Get-ChildItem "$env:LOCALAPPDATA\Programs\Swift\Toolchains" -Recurse -Filter 'swift.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($candidate) { $swiftExe = $candidate.FullName }
}
if ($swiftExe) {
  $swiftBin = Split-Path -Parent $swiftExe
  # Windows sin Visual Studio: shim link.exe/lib.exe con lld-link/llvm-lib y
  # junctions al SDK de Windows del toolchain (solo si faltan).
  $mig = Join-Path $env:TEMP 'opencode\mig'
  New-Item -ItemType Directory -Force -Path $mig | Out-Null
  if (-not (Test-Path "$mig\link.exe") -and (Test-Path 'C:\Program Files\LLVM\bin\lld-link.exe')) {
    Copy-Item 'C:\Program Files\LLVM\bin\lld-link.exe' "$mig\link.exe" -Force
  }
  if (-not (Test-Path "$mig\lib.exe") -and (Test-Path 'C:\Program Files\LLVM\bin\llvm-lib.exe')) {
    Copy-Item 'C:\Program Files\LLVM\bin\llvm-lib.exe' "$mig\lib.exe" -Force
  }
  $tcRoot = Split-Path -Parent (Split-Path -Parent $swiftBin)
  $winSdk = Get-ChildItem "$env:LOCALAPPDATA\Programs\Swift\Platforms" -Recurse -Directory -Filter 'Windows.sdk' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($winSdk) {
    foreach ($pair in @(
      @('usr\lib\swift\windows', 'usr\lib\swift\windows'),
      @('usr\lib\swift\shims', 'usr\lib\swift\shims'),
      @('usr\lib\swift_static\windows', 'usr\lib\swift_static\windows')
    )) {
      $dst = Join-Path $tcRoot $pair[0]
      $src = Join-Path $winSdk.FullName $pair[1]
      if ((Test-Path $src) -and -not (Test-Path $dst)) {
        New-Item -ItemType Junction -Path $dst -Target $src | Out-Null
      }
    }
  }
  $extra = (Get-ChildItem $swiftBin -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) -join ';'
  $paths = @($mig, $swiftBin) + @($extra -split ';' | Where-Object { $_ }) + @(
    "$env:LOCALAPPDATA\Programs\Swift\Runtimes\6.4.4\usr\bin",
    "$env:LOCALAPPDATA\Programs\Swift\Platforms\6.4.4\Windows.platform\Developer\Library\XCTest-6.4.4\usr\bin64",
    "$env:LOCALAPPDATA\Programs\Swift\Platforms\6.4.4\Windows.platform\Developer\Library\Testing-6.4.4\usr\bin64") | Where-Object { $_ -and (Test-Path $_) }
  $env:PATH = ($paths -join ';') + ';' + $env:PATH
  Push-Location packages\swift
  & $swiftExe test *> $null
  Report 'swift tests' $LASTEXITCODE
  Pop-Location
} else {
  Write-Host 'SKIP  swift (toolchain Swift no instalado en esta maquina)' -ForegroundColor Yellow
}

Write-Host "`n=== resumen ===" -ForegroundColor Cyan
Write-Host ("PASS: " + $passed.Count + "  FAIL: " + $failed.Count)
if ($failed.Count -gt 0) {
  Write-Host ("Fallaron: " + ($failed -join ', ')) -ForegroundColor Red
  Pop-Location
  exit 1
}
Pop-Location
exit 0