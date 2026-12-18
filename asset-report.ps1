# SPDX-License-Identifier: Unlicense
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$interactive = [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0 -and !$env:SSH_CONNECTION
# 防止错用通用版或旧采集器。分发时仍须通过受信渠道核对 ZIP 的外部哈希。
function Test-InventoryPackage {
	$sums = Join-Path $PSScriptRoot 'SHA256SUMS.txt'
	if (![IO.File]::Exists($sums)) { throw '请完整解压企业盘点专用包。' }
	$expected = @{}
	foreach ($line in [IO.File]::ReadAllLines($sums)) {
		if ($line -match '^([a-f0-9]{64})  (.+)$') { $expected[$Matches[2]] = $Matches[1] }
	}
	foreach ($name in 'nwinfo.exe','libcdi.dll','asset-inventory.ps1','asset-preview.ps1','asset-save.ps1','asset-report.ps1',
		'asset-report.cmd','asset-report.html','jep106.ids','WebView2/Microsoft.Web.WebView2.Core.dll',
		'WebView2/Microsoft.Web.WebView2.WinForms.dll','WebView2/WebView2Loader.dll') {
		$file = Join-Path $PSScriptRoot $name
		if (!$expected[$name] -or ![IO.File]::Exists($file) -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected[$name]) {
			throw "文件缺失或校验不一致，请重新解压专用包。异常文件 $name"
		}
	}
}

try {
	if (![Environment]::Is64BitProcess) { throw '本便携包需要 64 位 Windows。' }
	Test-InventoryPackage
	Add-Type -AssemblyName System.Windows.Forms
	. (Join-Path $PSScriptRoot 'asset-inventory.ps1')
	. (Join-Path $PSScriptRoot 'asset-preview.ps1')
	$profileRoot = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'NWinfo-A4\Preview-v1'
	Clear-OldPreviews $profileRoot
	$smart = $false
	$pdf = $null
	for ($i = 0; $i -lt $args.Count; $i++) {
		switch ($args[$i]) {
			'/smart' { $smart = $true }
			'/pdf' {
				$i++
				if ($pdf -or !$args[$i] -or [IO.Path]::GetExtension($args[$i]) -ine '.pdf') { throw '请指定一个新的本地 .pdf 路径。' }
				$pdf = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($args[$i])
				if (!(Test-InventoryPdfPath $pdf)) {
					throw '请指定本地已有目录中尚不存在的 PDF 文件。'
				}
			}
			default { throw '用法为 asset-report.cmd [/smart] [/pdf ".\清单.pdf"]' }
		}
	}
	if ($smart) {
		if (!$interactive) { throw '详细 SMART 检测需要本机窗口确认。' }
		$answer = [Windows.Forms.MessageBox]::Show('读取详细 SMART 信息可能唤醒休眠硬盘，读取异常时可能启用设备 SMART 功能。是否继续？',
			'硬盘详细检测', 'YesNo', 'Warning', 'Button2')
		if ($answer -ne 'Yes') { Write-Output '已取消，未执行采集。'; exit 0 }
	}
	$data = Invoke-Inventory $smart
	if ($interactive -or $pdf) {
		Show-Inventory $data $profileRoot $pdf
	} else {
		$nic = @($data.Network | Where-Object { $_ })
		$packs = if ($data.BatteryUnknown) { '未知，已跳过' } elseif ($data.ContainsKey('Battery')) { $data.Battery.Count } else { '无，已跳过' }
		Write-Output "采集成功。物理硬盘 $($data.Disks.Count) 块，物理网卡 $($nic.Count) 块，电池 $packs。未保存报告。"
		if ($data.NetworkUnavailable) { Write-Warning '未能读取网卡信息。' }
		foreach ($n in $nic) {
			Write-Output "$($n.Type) $($n.Status) IPv4=$($n.Unicasts.Count) Gateway=$($n.Gateways.Count) DNS=$($n.'DNS Servers'.Count)"
		}
		$data.Clear()
	}
} catch {
	[Console]::Error.WriteLine('清单生成失败。' + $_.Exception.Message)
	exit 1
}
