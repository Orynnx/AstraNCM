param([string]$CrtDirectory = 'C:\Program Files\Microsoft Visual Studio\18\Community\VC\Redist\MSVC\14.51.36231\x64\Microsoft.VC145.CRT')
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$version = [regex]::Match((Get-Content -LiteralPath (Join-Path $projectRoot 'pubspec.yaml') -Raw), '(?m)^version:\s*([^+\s]+)').Groups[1].Value
if (!$version) { throw 'pubspec.yaml 缺少版本号' }
$releaseRoot = Join-Path $projectRoot 'build/windows/x64/runner/Release'
$distribution = Join-Path $projectRoot 'dist'
$windowsBundle = Join-Path $distribution "AstraNCM-$version-Windows-x64"
if (!(Test-Path -LiteralPath (Join-Path $releaseRoot 'astra_ncm.exe'))) { throw 'Windows Release 未生成' }
if (!(Test-Path -LiteralPath (Join-Path $projectRoot 'build/app/outputs/flutter-apk/app-release.apk'))) { throw 'Android Release 未生成' }
New-Item -ItemType Directory -Path $windowsBundle -Force | Out-Null
Get-ChildItem -LiteralPath $releaseRoot | Where-Object { $_.Name -ne 'url_launcher_windows_plugin.dll' } | Copy-Item -Destination $windowsBundle -Recurse -Force
Get-ChildItem -LiteralPath $CrtDirectory -Filter '*.dll' | Copy-Item -Destination $windowsBundle -Force
foreach ($name in @('README.md','LICENSE','THIRD_PARTY_NOTICES.md')) {
    Copy-Item -LiteralPath (Join-Path $projectRoot $name) -Destination $windowsBundle -Force
}
Copy-Item -LiteralPath (Join-Path $projectRoot 'licenses') -Destination $windowsBundle -Recurse -Force
Copy-Item -LiteralPath (Join-Path $projectRoot 'docs') -Destination $windowsBundle -Recurse -Force
Copy-Item -LiteralPath (Join-Path $projectRoot 'build/app/outputs/flutter-apk/app-release.apk') -Destination (Join-Path $distribution "AstraNCM-$version-Android.apk") -Force
Compress-Archive -LiteralPath $windowsBundle -DestinationPath (Join-Path $distribution "AstraNCM-$version-Windows-x64.zip") -CompressionLevel Optimal -Force
Get-ChildItem -LiteralPath $distribution -File | Where-Object { $_.Extension -in '.apk','.zip','.exe' } | Get-FileHash -Algorithm SHA256 |
    ForEach-Object { "$($_.Hash.ToLower())  $([System.IO.Path]::GetFileName($_.Path))" } | Set-Content -LiteralPath (Join-Path $distribution 'SHA256SUMS.txt') -Encoding utf8
Get-ChildItem -LiteralPath $distribution -File | Select-Object Name,Length
