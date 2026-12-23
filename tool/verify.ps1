$ErrorActionPreference = 'Stop'

$flutter = 'D:\flutter\bin\flutter.bat'
$dart = 'D:\flutter\bin\dart.bat'
$env:JAVA_HOME = 'D:\java21'
$env:ANDROID_HOME = 'D:\Android\Sdk'

& $flutter pub get
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $flutter gen-l10n
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $dart format --output=none --set-exit-if-changed lib test integration_test
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $flutter analyze
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $flutter test
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Push-Location android
try {
    & .\gradlew.bat :app:compileDebugKotlin --no-daemon
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
