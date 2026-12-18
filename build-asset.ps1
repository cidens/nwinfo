# SPDX-License-Identifier: Unlicense
# 在专用源码工作区通过解决方案重新生成，禁止复用通用版发行文件。
param(
	[Parameter(Mandatory=$true)][string]$OutputDir,
	[string]$MSBuild,
	[string]$Nuget = 'nuget.exe',
	[string]$PackageSource,
	[string]$VersionFile = (Join-Path $PSScriptRoot 'asset-version.txt'),
	[datetime]$BuildDate = [DateTime]::Now,
	[switch]$VersionedZip
)
$ErrorActionPreference = 'Stop'
$OutputDir = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDir))
$dist = Join-Path $OutputDir 'NWinfo-A4-x64'
if (!$MSBuild) {
	$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
	$MSBuild = & $vswhere -latest -products '*' -version '[17.0,18.0)' -requires Microsoft.Component.MSBuild -find 'MSBuild\Current\Bin\MSBuild.exe' | Select-Object -First 1
}
if (!$MSBuild -or !(Test-Path -LiteralPath $MSBuild)) { throw '未找到 VS 2022 MSBuild。' }
$MSBuild = (Resolve-Path -LiteralPath $MSBuild).Path
$source = @()
if ($PackageSource) { $source = @('-Source', $PackageSource) }
$utf8 = [Text.UTF8Encoding]::new($false)
$webVersion = '1.0.3405.78'
$web = Join-Path $PSScriptRoot "packages\Microsoft.Web.WebView2.$webVersion"

function Test-AssetBinary([string]$File) {
	$bytes = [IO.File]::ReadAllBytes($File)
	$pe = [BitConverter]::ToInt32($bytes, 60)
	if ([BitConverter]::ToUInt16($bytes, $pe+4) -ne 0x8664) { throw '构建文件不是 x64 格式。' }
	$text = [Text.Encoding]::ASCII.GetString($bytes).Replace([string][char]0,'')
	if ($File.EndsWith('.exe') -and (!$text.Contains('NWinfo-A4-') -or !$text.Contains('--disk=hd,phys,no-vol,no-smart'))) {
		throw '没有检测到专用构建标记。'
	}
	foreach ($token in 'BackupProductKeyDefault','DigitalProductId','Product Key','config Winmgmt','ChangeServiceConfig',
		'CreateServiceW','StartServiceW','PawnIOSetup.exe','ipify.org','ipapi.co') {
		if ($text.Contains($token)) { throw "专用版静态检查未通过，发现 $token。" }
	}
}

# 版本文件记录下一次发行号。独占到打包结束，防止两个任务使用同一版本。
$VersionFile = (Resolve-Path -LiteralPath $VersionFile).Path
Push-Location -LiteralPath $PSScriptRoot
$counter = $null
try {
	$counter = [IO.File]::Open($VersionFile, 'Open', 'ReadWrite', 'None')
	$reader = [IO.StreamReader]::new($counter, $utf8, $true, 1024, $true)
	try { $number = $reader.ReadToEnd().Trim() } finally { $reader.Dispose() }
	if ($number -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') { throw '版本文件应为 1.0.0 这样的三段版本号。' }
	$version = $number + '-' + $BuildDate.ToString('yyyyMMdd',[Globalization.CultureInfo]::InvariantCulture)
	$archive = if ($VersionedZip) { "$dist-$version.zip" } else { "$dist.zip" }
	if ((Test-Path -LiteralPath $dist) -or (Test-Path -LiteralPath $archive) -or (Test-Path -LiteralPath "$archive.sha256")) {
		throw '请换用新的输出目录，避免混入旧文件。'
	}
	$current = [version]$number
	$next = $current.ToString(2) + '.' + ($current.Build + 1)

	& $Nuget restore nwinfo.sln -NonInteractive -PackagesDirectory .\packages -MSBuildPath (Split-Path $MSBuild) @source
	if ($LASTEXITCODE) { throw '还原解决方案依赖失败。' }
	& $Nuget install Microsoft.Web.WebView2 -Version $webVersion -NonInteractive -OutputDirectory .\packages @source
	if ($LASTEXITCODE) { throw '还原 WebView2 SDK 失败。' }
	& $MSBuild nwinfo.sln /m:3 /nologo '/t:libcdi:Rebuild;nwinfo:Rebuild' /p:Configuration=Release /p:Platform=x64 /p:PlatformToolset=v143 /p:WindowsTargetPlatformVersion=10.0.22621.0 /p:NWinfoAssetOnly=true /v:minimal
	if ($LASTEXITCODE) { throw '解决方案编译失败。' }
	$bin = Join-Path $PSScriptRoot 'x64\Release'
	foreach ($file in 'nwinfo.exe','libcdi.dll') { Test-AssetBinary (Join-Path $bin $file) }

	[void][IO.Directory]::CreateDirectory($OutputDir)
	[void](New-Item -ItemType Directory -Path $dist)
	[void][IO.Directory]::CreateDirectory("$dist\WebView2")
	[void][IO.Directory]::CreateDirectory("$dist\licenses")
	Copy-Item -LiteralPath "$bin\nwinfo.exe","$bin\libcdi.dll",'ids\jep106.ids','asset-report.cmd',
		'asset-report.ps1','asset-inventory.ps1','asset-preview.ps1','asset-save.ps1','asset-report.html','docs\使用说明.md','LICENSE' -Destination $dist
	Copy-Item -LiteralPath 'libcdi\LICENSE.txt' -Destination "$dist\licenses\libcdi.txt"
	Copy-Item -LiteralPath 'libcpuid\COPYING' -Destination "$dist\licenses\libcpuid.txt"
	Copy-Item -LiteralPath "$web\lib\net462\Microsoft.Web.WebView2.Core.dll","$web\lib\net462\Microsoft.Web.WebView2.WinForms.dll",
		"$web\runtimes\win-x64\native\WebView2Loader.dll","$web\LICENSE.txt","$web\NOTICE.txt" -Destination "$dist\WebView2"

	# 桌面和网页共用模板标题。在生成校验清单前只修改输出副本。
	$htmlPath = Join-Path $dist 'asset-report.html'
	$html = [IO.File]::ReadAllText($htmlPath)
	$marker = ' · NWinfo</title>'
	if (!$html.Contains($marker)) { throw '缺少资产清单标题，无法写入版本号。' }
	[IO.File]::WriteAllText($htmlPath, $html.Replace($marker," · NWinfo $version</title>"), $utf8)

	$manifest = foreach ($file in Get-ChildItem -LiteralPath $dist -File -Recurse | Sort-Object FullName) {
		$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName).Hash.ToLowerInvariant()
		$hash + '  ' + $file.FullName.Substring($dist.Length+1).Replace('\','/')
	}
	[IO.File]::WriteAllLines("$dist\SHA256SUMS.txt", [string[]]$manifest, $utf8)
	Add-Type -AssemblyName System.IO.Compression.FileSystem
	# Windows PowerShell 5.1 的 CreateFromDirectory 默认使用反斜杠，显式使用 ZIP 目录分隔符。
	$zip = [IO.Compression.ZipFile]::Open($archive, 'Create', [Text.Encoding]::UTF8)
	try {
		foreach ($file in Get-ChildItem -LiteralPath $dist -File -Recurse | Sort-Object FullName) {
			$entry = 'NWinfo-A4-x64/' + $file.FullName.Substring($dist.Length+1).Replace('\','/')
			[void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $entry, 'Optimal')
		}
	} finally { $zip.Dispose() }
	$sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash.ToLowerInvariant()
	[IO.File]::WriteAllText("$archive.sha256",$sha + '  ' + [IO.Path]::GetFileName($archive) + [Environment]::NewLine,$utf8)
	$bytes = $utf8.GetBytes($next + [Environment]::NewLine)
	$counter.Position = 0
	$counter.Write($bytes, 0, $bytes.Length)
	$counter.SetLength($bytes.Length)
	$counter.Flush($true)
	Write-Output "便携包已生成 $archive  版本 $version"
	Write-Output "SHA-256 $sha"
} finally {
	if ($counter) { $counter.Dispose() }
	Pop-Location
}
