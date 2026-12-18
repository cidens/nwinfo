# SPDX-License-Identifier: Unlicense
# 只使用模拟数据，不调用采集程序、硬件接口或实体打印机。
param([string]$PreviewPdf, [string]$PackageDir, [switch]$MockCollector)
if ($MockCollector) {
	[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
	if ($args -notcontains '--output=-') { exit 2 }
	[Console]::WriteLine('{"libnw":"DEMO","Driver":"NOT FOUND","Disks":[{"HW Name":"管道模拟盘","GPT GUID":"DROP-ME"}]}')
	exit 0
}
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
Add-Type -AssemblyName System.Windows.Forms
foreach ($name in 'asset-report.ps1','asset-preview.ps1','asset-save.ps1','asset-inventory.ps1') {
	$parseErrors = $null
	[void][Management.Automation.Language.Parser]::ParseFile((Join-Path $project $name), [ref]$null, [ref]$parseErrors)
	if ($parseErrors.Count) { throw $parseErrors[0] }
}
if ($PackageDir) {
	# 只提取并验证校验函数，不执行脚本入口或采集程序。
	$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PackageDir 'asset-report.ps1'), [ref]$null, [ref]$parseErrors)
	$fn = $ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-InventoryPackage' }, $false)
	if (!$fn -or $parseErrors.Count) { throw '启动器校验函数不可用' }
	& { param($PSScriptRoot) & $fn.Body.GetScriptBlock() } $PackageDir
	$html = [IO.File]::ReadAllText((Join-Path $PackageDir 'asset-report.html'))
	if ($html -notmatch '<title>电脑硬件资产清单 · NWinfo (\d+\.\d+\.\d+-\d{8})</title>') { throw '便携版标题缺少版本号' }
	Write-Output "便携包内运行文件校验通过，标题版本 $($Matches[1])"
}
. "$project\asset-inventory.ps1"
. "$project\asset-preview.ps1"
function Assert-True([bool]$Condition, [string]$Label) { if (!$Condition) { throw $Label } }
$name = 'NWinfo-A4-' + [guid]::NewGuid().ToString('N')
$pipe = New-InventoryPipe $name
$client = [IO.Pipes.NamedPipeClientStream]::new('.', $name, 'Out')
try {
	$wait = $pipe.BeginWaitForConnection($null, $null)
	if ([Security.Principal.WindowsIdentity]::GetCurrent().Groups.Value -contains 'S-1-5-2') {
		$denied = $false
		try { $client.Connect(1000) }
		catch { $denied = $_.Exception.GetBaseException() -is [UnauthorizedAccessException] }
		Assert-True $denied '网络登录不应能连接桌面管道'
	} else {
		$client.Connect(3000)
		$pipe.EndWaitForConnection($wait)
		$client.WriteByte(42)
		$client.Dispose()
		Assert-True ($pipe.ReadByte() -eq 42) '模拟本机管道连接失败'
	}
} finally { $client.Dispose(); $pipe.Dispose() }
foreach ($p in 'Present','Absent','Unknown') {
	$options = @(Get-InventoryArguments $false $p)
	Assert-True (($options -contains '--battery') -eq ($p -eq 'Present')) '电池参数错误'
	Assert-True ($options -contains '--disk=hd,phys,no-vol,no-smart') '默认应跳过 SMART'
}
Assert-True ((Get-InventoryArguments $true 'Absent') -contains '--disk=hd,phys,no-vol') '详细检测参数错误'
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -and !(Test-Path -LiteralPath "$project\nwinfo.exe")) {
	& {
		# 仅在无采集器的测试目录中用 Windows PowerShell 子进程代替硬件查询。
		$stub = $PSCommandPath
		function Join-Path($Base, $Child) {
			if ($Child -ne 'nwinfo.exe') { throw '意外的模拟路径' }
			return "$PSHOME\powershell.exe"
		}
		function Get-InventoryArguments {
			if ($path -ne "$PSHOME\powershell.exe") { throw '模拟进程错误' }
			'-NoProfile','-NonInteractive','-File',('"' + $stub + '"'),'-MockCollector'
		}
		function Get-BatteryPresence { 'Absent' }
		function Test-InventoryWmi { $false }
		$sample = Invoke-Inventory $false
		Assert-True ($sample.Disks[0].'HW Name' -eq '管道模拟盘' -and $sample.NetworkUnavailable -and
			!$sample.Disks[0].ContainsKey('GPT GUID')) '匿名管道或字段筛选错误'
		Write-Output 'UTF-8 匿名管道测试通过'
	}
}
$raw = ConvertFrom-Json @'
{
 "libnw":"DEMO", "Driver":"NOT FOUND",
 "Mainboard":{"Manufacturer":"演示厂商","Board Name":"演示主板","System UUID":"DROP-ME","Serial Number":"MB-DEMO","Enclosure Type":"Notebook","System Product":"模拟整机"},
 "SMBIOS":[{"Table Type":0,"Version":"BIOS-DEMO"},{"Table Type":1,"Serial Number":"PC-DEMO","UUID":"DROP-ME"},{"Table Type":4,"Processor Version":"处理器样例","Core Count":8},{"Table Type":17,"Manufacturer":"示例","Part Number":"模拟内存","Device Size":17179869184}],
 "CPUID":{"Processor Count":1,"CPU0":{"Brand":"样例","Logical CPUs":16,"Raw":"DROP-ME"}},
 "Disks":[{"HW Name":"测试盘","Size":512000000000,"Type":"NVMe","SSD":true,"GPT GUID":"DROP-ME","Power On Time (Hours)":0}],
 "GPU":[{"Device":"示例显卡"}],"PCI":[],"Display":[{"ID":"模拟屏幕","Max Resolution":"1920x1080"}],
 "Battery":{"BAT0":{"Name":"模拟电池","Manufacturer":"示例","ID":"DROP-ME","Path":"DROP-ME","Serial Number":"DEMO-BAT","Designed Capacity":"60000 mWh","Full Charged Capacity":"51000 mWh","Charge cycles":326}},
 "Network":[{"WLAN Profile":"DROP-ME"}]
}
'@
$data = ConvertTo-Inventory $raw 'Present' $false
Assert-True ((ConvertTo-Json $data -Depth 8) -notmatch 'DROP-ME|Power On Time') '原始字段残留'
Assert-True ($data.SMBIOS.Count -eq 4 -and $data.SMBIOS[0].Version -eq 'BIOS-DEMO' -and $data.Battery.Count -eq 1 -and $data.CPUID.Count -eq 1) '数据映射失败'
Assert-True (!(ConvertTo-Inventory $raw 'Absent' $false).ContainsKey('Battery')) '不应输出电池'
Assert-True ((ConvertTo-Inventory $raw 'Unknown' $false).BatteryUnknown) '未标注未知'
Assert-True ((ConvertTo-Inventory $raw 'Present' $true).Disks[0].ContainsKey('Power On Time (Hours)')) 'SMART 零值丢失'
$nvme = [pscustomobject]@{
	'HW Name' = '模拟盘'
	'SMART Format' = 'RawValues(7)'
	'SMART 01' = '00000000000000 Critical Warning'
	'SMART 03' = '00000000000064 Available Spare'
	'SMART 04' = '0000000000000A Available Spare Threshold'
	'SMART 0E' = '00000000000000010000000000000000 Media and Data Integrity Errors'
	'SMART 0F' = 'DROP-ME'
}
$ata = [pscustomobject]@{
	'HW Name' = '模拟盘'
	'SMART Format' = 'Cur Wor Thr RawValues(6)'
	'SMART 01' = '100 100 001 0000000000FF Read Error Rate'
	'SMART 05' = '100 100 001 00000000000F Reallocated Sectors Count'
	'SMART C5' = '100 100 --- 000000000002 Current Pending Sector Count'
	'SMART C6' = '100 100 000 000000000000 Uncorrectable Sector Count'
	'SMART BB' = '100 100 --- 000000000003 Reported Uncorrectable Errors'
	'SMART A1' = '100 100 --- 000000000014 Number of Valid Spare Blocks'
	'SMART AA' = '100 100 010 000000000007 Bad Block Count'
	'SMART 0E' = 'DROP-ME'
}
$fixture = [pscustomobject]@{Disks=@($nvme,$ata)}
$basic = ConvertTo-Inventory $fixture 'Absent' $false
Assert-True (!$basic.ContainsKey('SmartRequested') -and $basic.Disks[0].Count -eq 1 -and $basic.Disks[1].Count -eq 1) '默认模式泄漏详细信息'
$detail = ConvertTo-Inventory $fixture 'Absent' $true
$a,$b = $detail.Disks
Assert-True ($detail.SmartRequested -and $a.'Media and Data Integrity Errors' -ceq '18446744073709551616') 'NVMe 计数丢失精度'
Assert-True ($a.'Critical Warning' -eq 0 -and $a.'Available Spare' -eq 100 -and $a.'Available Spare Threshold' -eq 10) 'NVMe 告警或备用空间错误'
Assert-True ($b.'Reallocated Sectors' -eq 15 -and $b.'Pending Sectors' -eq 2 -and $b.'Uncorrectable Sectors' -eq 0 -and $b.'Reported Errors' -eq 3 -and $b.'Spare Blocks' -eq 20) 'SATA 指标错误'
Assert-True (!$b.ContainsKey('Critical Warning') -and (ConvertTo-Json $detail -Depth 6) -notmatch 'DROP-ME|SMART |Bad Block Count') '不应保留原始 SMART 数据'
$nvme.'SMART 0E' = '00000000000000 Media and Data Integrity Errors'
$nvme.'SMART 03' = '00000000000064 Vendor Specific'
$a = (ConvertTo-Inventory $fixture 'Absent' $true).Disks[0]
Assert-True ($a.'Media and Data Integrity Errors' -ceq '0' -and !$a.ContainsKey('Available Spare')) '零次错误与无法识别的属性不能混淆'
Write-Output 'SMART 模拟盘指标和默认隔离验证通过'
# 网卡样例仅使用文档保留网段和本地管理的模拟 MAC 地址。
function Get-NetAdapter {
	[pscustomobject]@{ifIndex=1;InterfaceType=6;InterfaceDescription='模拟有线网卡';PermanentAddress='020000000001';Status='Up';HardwareInterface=$true}
	[pscustomobject]@{ifIndex=2;InterfaceType=71;InterfaceDescription='模拟 Wi-Fi';MacAddress='020000000002';Status='Disconnected';HardwareInterface=$true}
	[pscustomobject]@{ifIndex=3;InterfaceType=6;InterfaceDescription='VPN';HardwareInterface=$true}
	[pscustomobject]@{ifIndex=4;InterfaceType=6;InterfaceDescription='模拟蓝牙设备';HardwareInterface=$true;NdisPhysicalMedium=10}
}
function Get-NetIPAddress {
	foreach ($ip in '192.0.2.8','192.0.2.9','192.0.2.8','127.0.0.1') {
		[pscustomobject]@{InterfaceIndex=1; AddressState='Preferred';IPAddress=$ip}
	}
	[pscustomobject]@{InterfaceIndex=2; AddressState='Preferred';IPAddress='192.0.2.3'}
}
function Get-NetRoute {
	foreach ($i in 1,2) { [pscustomobject]@{InterfaceIndex=$i;DestinationPrefix='0.0.0.0/0';NextHop='192.0.2.1'} }
}
function Get-DnsClientServerAddress {
	[pscustomobject]@{InterfaceIndex=1;ServerAddresses=@('192.0.2.1','192.0.2.2')}
	[pscustomobject]@{InterfaceIndex=2;ServerAddresses=@('198.51.100.1')}
}
$data.Network = @(Get-InventoryAdapters)
Assert-True ($data.Network.Count -eq 2 -and $data.Network[0].Unicasts.Count -eq 2 -and $data.Network[0].Gateways[0] -eq '192.0.2.1' -and $data.Network[1].Unicasts.Count -eq 0 -and $data.Network[1].Gateways.Count -eq 0 -and $data.Network[1].'DNS Servers'[0] -eq '198.51.100.1') '网卡关联错误'
$root = Join-Path ([IO.Path]::GetTempPath()) ('NWinfo-Test-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
# 登记只使用虚构标识和临时目录，覆盖首次写入、恢复、再次编辑及失败保护。
& {
	$id = [guid]::NewGuid()
	$path = Get-RegistrationPath $root $id 'BOARD-A'
	$other = Get-RegistrationPath $root ([guid]::NewGuid()) 'BOARD-A'
	Assert-True ($path -ne $other -and $path -ne (Get-RegistrationPath $root $id 'BOARD-B')) '不同电脑混用登记资料'
	Assert-True ((Read-Registration $path).Count -eq 0) '首次启动应为空'
	Write-Registration $path '{"asset":"DEMO-001","notes":"第一行\n第二行","user":"示例用户","serial":""}'
	$r = Read-Registration (Get-RegistrationPath $root $id 'BOARD-A')
	Assert-True ($r.asset -eq 'DEMO-001' -and $r.user -eq '示例用户' -and $r.serial -ceq '' -and $r.notes.Contains([char]10)) '登记恢复错误'
	Assert-True ((Read-Registration $other).Count -eq 0) '错误复用另一台电脑的登记'
	$state = @{path=$path;dirty=$true}
	$core = [pscustomobject]@{reply=$null}
	$core | Add-Member ScriptMethod PostWebMessageAsJson { param($msg) $this.reply = ConvertFrom-Json $msg }
	Invoke-RegistrationSave $state $core '{"asset":"DEMO-002","department":"示例部门"}'
	$r = Read-Registration $path
	Assert-True (!$state.dirty -and !$core.reply.error -and $r.asset -eq 'DEMO-002' -and !$r.user) '手动保存或清空失败'
	foreach ($bad in '{"path":"../unexpected.json"}','{"asset":42}',('{"asset":"' + 'a'*65 + '"}')) {
		$rejected = $false
		try { Write-Registration $path $bad } catch { $rejected = $true }
		Assert-True ($rejected -and (Read-Registration $path).asset -eq 'DEMO-002') '未保护登记资料'
	}
	Write-Registration $path '{}'
	Assert-True ((Read-Registration $path).Count -eq 0) '清空后又恢复旧值'
	[IO.File]::WriteAllText($path,'broken')
	$rejected = $false
	try { Write-Registration $path '{}' } catch { $rejected = $true }
	Assert-True ($rejected -and [IO.File]::ReadAllText($path) -eq 'broken') '覆盖了损坏的原件'
	[IO.File]::Delete($path)
	[IO.Directory]::Delete([IO.Path]::GetDirectoryName($path))
}
Write-Output '登记资料恢复、修改、清空、设备隔离和失败保护通过'
# 虚拟卷挂载到本次测试目录，不访问实际移动设备。
& {
	$mock = [pscustomobject]@{ Root=$root;Id='vol-A';Label='模拟盘' }
	function Get-InventoryUsbVolumes { $mock }
	$name = Get-InventoryPdfName
	Assert-True ($name -match '-\d{4}-\d{2}-\d{2}-资产清单\.pdf$') '文件命名错误'
	$stickerName = Get-InventoryPdfName $true
	Assert-True ($stickerName -match '-\d{4}-\d{2}-\d{2}-机箱便签\.pdf$') '便签文件命名错误'
	Assert-True ((Get-UsbPdfPath $mock $stickerName) -eq (Join-Path $root $stickerName)) '便签路径错误'
	$path = Get-UsbPdfPath $mock $name
	Assert-True ((Test-InventoryPdfPath $path) -and !(Test-InventoryPdfPath '\\example\share\report.pdf')) '路径范围错误'
	$stream = [IO.MemoryStream]::new([byte[]](1,2,3,4))
	try {
		Write-InventoryPdf $stream $path
		Assert-True ([IO.File]::Exists($path) -and !(Test-InventoryPdfPath $path)) '已有文件不能覆盖'
		$next = Get-UsbPdfPath $mock $name
		Assert-True ($next.EndsWith(' (2).pdf')) '重名未编号'
		$blocked = $false
		try { Write-InventoryPdf $stream $path } catch { $blocked = $true }
		Assert-True ($blocked -and [IO.File]::ReadAllBytes($path).Length -eq 4) '覆盖了原有文件'
		$blocked = $false
		try { Write-InventoryPdf $stream $next } catch { $blocked = $true }
		Assert-True ($blocked -and ![IO.File]::Exists($next)) '空文件残留'
		$swapped = [pscustomobject]@{ Root=$root;Id='vol-B' }
		$blocked = $false
		try { [void](Get-UsbPdfPath $swapped $name) } catch { $blocked = $true }
		Assert-True $blocked '未拦截相同盘符下的换盘'
		$mock = $null
		$blocked = $false
		try { [void](Get-UsbPdfPath $swapped $name) } catch { $blocked = $true }
		Assert-True $blocked '未拦截已拔出的盘符'
	} finally {
		$stream.Dispose()
		if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
	}
}
Write-Output 'PDF 保存、同名保护、失败清理、换盘和拔盘测试通过'
$lease = [IO.File]::Open((Join-Path $root ('a'*32+'.lock')), 'CreateNew', 'Write', 'None')
[void][IO.Directory]::CreateDirectory((Join-Path $root ('a'*32)))
Clear-OldPreviews $root
Assert-True ([IO.Directory]::Exists((Join-Path $root ('a'*32)))) '误清理其他会话'
$lease.Dispose()
Clear-OldPreviews $root
Assert-True ((Get-ChildItem -LiteralPath $root -Force | Measure-Object).Count -eq 0) '会话未清理'
Write-Output '参数、地址关联、白名单和会话隔离测试通过'
if ($PreviewPdf) {
	# 测试 SSH 无界面打印时，先创建一个不发请求的预连接，真实请求仍应被处理。
	$preconnect = [Net.Sockets.TcpClient]::new()
	try {
		& {
			function Start-Process {
				param($FilePath, [string[]]$ArgumentList, $WindowStyle, [switch]$PassThru)
				$uri = [uri]$ArgumentList[-1]
				Assert-True ($uri.Host -eq '127.0.0.1' -and [IO.Path]::GetFileName($FilePath) -eq 'msedge.exe') '应只使用本机 Edge 和回环地址'
				$preconnect.Connect([Net.IPAddress]::Loopback, $uri.Port)
				Microsoft.PowerShell.Management\Start-Process @PSBoundParameters
			}
			Show-Inventory $data $root $PreviewPdf
		}
	} finally { $preconnect.Dispose() }
	Assert-True (!$data.Count -and (Get-Item -LiteralPath $PreviewPdf).Length -gt 1000) '预览或 PDF 异常'
}
[IO.Directory]::Delete($root)
