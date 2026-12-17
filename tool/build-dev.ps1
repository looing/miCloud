param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('arm64','x64','windows','linux')]
    [string]$Target
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root
$local = Join-Path $root '.micloud'
$out = Join-Path $root 'dist/dev'
New-Item -ItemType Directory -Force -Path $local,$out | Out-Null
$config = Join-Path $local 'dev.json'
if (!(Test-Path $config)) { Copy-Item "$PSScriptRoot/dev.example.json" $config }
$cfg = Get-Content -LiteralPath $config -Encoding UTF8 -Raw | ConvertFrom-Json
if ($cfg.flutterSdk) { $env:Path = "$($cfg.flutterSdk)\bin;$env:Path" }
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:RUSTUP_DIST_SERVER = 'https://rsproxy.cn'
$env:GOPROXY = 'https://goproxy.cn,https://proxy.golang.org,direct'
$version = $cfg.version
if (!$version) {
    $version = (Select-String '^version: ([^+ ]+)' pubspec.yaml).Matches[0].Groups[1].Value
}
if ($version -cnotmatch '^(0|[1-9][0-9]{0,2})(\.(0|[1-9][0-9]{0,2})){2}$') { throw "Invalid version in $config" }
if ($cfg.channel -cnotin 'stable','beta') { throw "Expected stable or beta in $config" }
$defines = @('APP_ENV=dev',"UPDATE_CHANNEL=$($cfg.channel)")
foreach ($key in 'PANEL_BASE_URL','MICLOUD_BASE_URL','PANEL_WEB_URL') {
    $value = ([string]$cfg.$key).Trim()
    if (!$value -and $Target -eq 'arm64') {
        $port = @{PANEL_BASE_URL=8080; MICLOUD_BASE_URL=2002; PANEL_WEB_URL=9527}[$key]
        $value = "http://127.0.0.1:$port"
    }
    if ($value) {
        $uri = [uri]$value
        if (!$uri.IsAbsoluteUri -or $uri.Scheme -notin 'http','https' -or !$uri.Host -or $uri.UserInfo -or $uri.Fragment -or $uri.Query) {
            throw "Invalid service root for $key in $config"
        }
        $defines += "$key=$value"
    }
}
Write-Host "miCloud $version ($Target, $($cfg.channel))"
$lock = [IO.File]::Open("$local\build.lock",'OpenOrCreate','ReadWrite','None')
try {
    $date = Get-Date -Format yyyyMMdd
    $counter = Join-Path $local 'build-sequence.txt'
    $seq = 1
    if ((Test-Path $counter) -and ((Get-Content $counter -Raw).Trim() -match "^$date-(\d+)$")) {
        $seq += [int]$Matches[1]
    }
    $buildId = '{0}-{1:D2}' -f $date, $seq
    Set-Content -Path $counter -Value $buildId -Encoding Ascii
    $defines += "MICLOUD_BUILD_ID=$buildId"
    Write-Host "Build $buildId"
    if ($Target -eq 'linux') {
        $paths = @('assets','lib','linux','plugins','services/helper','core','pubspec.yaml','pubspec.lock','build_config.yaml','arb','analysis_options.yaml','lint_options.yaml')
        $files = @(git -c core.quotepath=false ls-files --recurse-submodules -- @paths)
        if ($LASTEXITCODE) { throw 'Cannot enumerate project sources' }
        $files += @(git -c core.quotepath=false ls-files --others --exclude-standard -- @paths)
        if ($LASTEXITCODE) { throw 'Cannot enumerate new sources' }
        $list = "$local/linux-files.txt"
        [IO.File]::WriteAllLines($list, $files, [Text.UTF8Encoding]::new($false))
        & tar.exe -cf "$local/linux-src.tar" -T $list
        if ($LASTEXITCODE) { throw 'Could not stage Linux sources' }
        $distro = 'Ubuntu-24.04'
        $wslRoot = (wsl.exe -d $distro -u root --exec wslpath -a ($root.Replace('\','/')))
        if ($LASTEXITCODE) { throw 'WSL Ubuntu-24.04 unavailable' }
        & wsl.exe -d $distro -u root --exec bash "$wslRoot/tool/build-linux-dev.sh" $wslRoot $version @defines
        if ($LASTEXITCODE) { throw 'Linux build failed' }
        $package = "$out/miCloud-$version-linux-x64-debug.tar.gz"
    } else {
        & flutter --no-version-check pub get --offline
        if ($LASTEXITCODE) {
            & flutter --no-version-check pub get
            if ($LASTEXITCODE) { throw 'Flutter dependency resolution failed' }
        }
        if ($Target -eq 'windows') {
            $atl = Get-ChildItem "$local\atl\Contents\VC\Tools\MSVC\*\atlmfc" -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($atl) {
                $env:CL = "/I`"$($atl.FullName)\include`""
                $env:LINK = "/LIBPATH:`"$($atl.FullName)\lib\x64`""
            }
            $flags = @($defines | ForEach-Object { "--dart-define=$_" })
            & flutter --no-version-check build windows --debug --no-pub "--build-name=$version" @flags
            if ($LASTEXITCODE) { throw 'Windows build failed' }
            $folder = 'build/windows/x64/runner/Debug'
            if (!(Test-Path "$folder/miCloud.exe")) { throw 'Missing miCloud.exe' }
            $package = "$out/miCloud-$version-windows-x64-debug.zip"
            & tar.exe -a -cf $package --exclude 'FlClash.exe' --exclude '*.pdb' -C $folder .
            if ($LASTEXITCODE) { throw 'Could not archive Windows build' }
        } else {
            if ($cfg.androidSdk) { $env:ANDROID_HOME = $cfg.androidSdk }
            if (!$env:ANDROID_HOME) { $env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk" }
            $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
            $env:ANDROID_NDK_HOME = "$env:ANDROID_HOME\ndk\28.2.13676358"
            if ($cfg.javaHome) { $env:JAVA_HOME = $cfg.javaHome }
            if (Test-Path "$local\llvm\libclang.dll") { $env:LIBCLANG_PATH = "$local\llvm" }
            $env:Path = "$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:Path"
            if (!(Test-Path $env:ANDROID_NDK_HOME)) { throw "Missing NDK r28c in $env:ANDROID_HOME" }
            $flutterSdk = Split-Path (Split-Path (Get-Command flutter).Source)
            $props = 'android/local.properties'
            if (!(Test-Path $props)) {
                @("sdk.dir=$env:ANDROID_HOME","flutter.sdk=$flutterSdk") -replace '\\','/' | Set-Content $props -Encoding ASCII
            }
            $encoded = ($defines | ForEach-Object { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_)) }) -join ','
            $gradleArgs = @('-I',"$PSScriptRoot/dev-mirrors.gradle",'-Pkotlin.incremental=false','--max-workers=6',
                '-Dorg.gradle.internal.http.connectionTimeout=8000','-Dorg.gradle.internal.http.socketTimeout=20000',
                "-Ptarget-platform=android-$Target","-PmiCloudBuildName=$version","-Pdart-defines=$encoded",':app:assembleDebug')
            Push-Location android
            try {
                & .\gradlew.bat @gradleArgs
                if ($LASTEXITCODE) { throw 'Android build failed' }
            } finally { Pop-Location }
            $dir = 'build/app/outputs/apk/debug'
            $meta = Get-Content "$dir/output-metadata.json" -Raw | ConvertFrom-Json
            $apk = $meta.elements[0]
            if ($meta.applicationId -ne 'io.github.looing.micloud.dev' -or $apk.versionName -ne $version) {
                throw 'Unexpected APK application ID or version'
            }
            $package = "$out/miCloud-$version-android-$Target-debug.apk"
            Copy-Item -LiteralPath "$dir/$($apk.outputFile)" -Destination $package -Force
            Write-Host "versionCode: $($apk.versionCode)"
        }
    }
    $hash = (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash
    "$hash  $(Split-Path $package -Leaf)" | Set-Content "$package.sha256" -Encoding ASCII
    Write-Host "Package: $package"
    Write-Host "SHA256: $hash"
} finally { $lock.Dispose() }
