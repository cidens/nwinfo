# SPDX-License-Identifier: Unlicense
# 只查询本机，不在服务未运行时使用会触发 WMI 的 Cmdlet。
function Test-InventoryWmi {
	try { return (Get-Service -Name Winmgmt -ErrorAction Stop).Status -eq 'Running' }
	catch { return $false }
}

function Get-BatteryPresence {
	try {
		$flags = [int][System.Windows.Forms.SystemInformation]::PowerStatus.BatteryChargeStatus
		if ($flags -eq 255) { return 'Unknown' }
		if ($flags -band 128) { return 'Absent' }
		return 'Present'
	} catch { return 'Unknown' }
}

function Get-InventoryAdapters {
	# 不使用 NWinfo 的 --net，避免读取 Wi-Fi 配置名、地址以外的网络信息和流量计数。
	$cards = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object {
		$_.HardwareInterface -and !$_.Virtual -and $_.InterfaceType -in 6,71 -and
		$_.NdisPhysicalMedium -ne 10 -and
		$_.InterfaceDescription -notmatch 'Bluetooth|蓝牙|VPN|virtual|虚拟|loopback|tunnel|miniport|wireguard|Hyper-V|VMware|\bTAP[- ]'
	} | Sort-Object { $_.ifIndex })
	if (!$cards.Count) { return }
	$ips = @(Get-NetIPAddress -AddressFamily IPv4 -PolicyStore ActiveStore -Type Unicast -ErrorAction Stop |
		Where-Object { $_.AddressState -eq 'Preferred' -and $_.IPAddress -notmatch '^(127\.|0\.)' })
	$routes = @(Get-NetRoute -AddressFamily IPv4 -PolicyStore ActiveStore -ErrorAction Stop |
		Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' -and $_.NextHop -ne '0.0.0.0' } | Sort-Object RouteMetric)
	$dns = @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop)
	foreach ($card in $cards) {
		$ix = $card.ifIndex
		$connected = $card.Status -eq 'Up'
		@{
			Description = [string]$card.InterfaceDescription
			Type = if ($card.InterfaceType -eq 71) { 'IEEE 802.11 Wireless' } else { 'Ethernet' }
			Status = switch ($card.Status) { 'Up' { 'Active' } 'Disabled' { 'Disabled' } default { 'Deactive' } }
			'Permanent Address' = [string]$card.PermanentAddress
			'MAC Address' = [string]$card.MacAddress
			Unicasts = @(if ($connected) { $ips | Where-Object InterfaceIndex -eq $ix | ForEach-Object { $_.IPAddress } | Select-Object -Unique })
			Gateways = @(if ($connected) { $routes | Where-Object InterfaceIndex -eq $ix | ForEach-Object { $_.NextHop } | Select-Object -Unique })
			'DNS Servers' = @($dns | Where-Object InterfaceIndex -eq $ix | ForEach-Object { $_.ServerAddresses } | Select-Object -Unique)
		}
	}
}

# 只向页面投递打印所用的标量字段。不要将原始节点、原始文件名或设备路径带入输出。
function Select-InventoryFields($Item, [string]$Names) {
	$row = @{}
	foreach ($key in $Names.Split('|')) {
		$value = $Item.$key
		if ($value -is [string] -or $value -is [ValueType]) { $row[$key] = $value }
	}
	return $row
}

# SMART 编号有重叠。先核对 libcdi 格式和指标名称，再提取清单所需的标量。
function Add-InventoryDiskHealth($Item, [hashtable]$Row) {
	if ($Item.'SMART Format' -eq 'RawValues(7)') {
		$fields = @{
			'01' = 'Critical Warning'
			'03' = 'Available Spare'
			'04' = 'Available Spare Threshold'
			'0E' = 'Media and Data Integrity Errors'
		}
		foreach ($id in $fields.Keys) {
			$key = $fields[$id]
			$value = $Item."SMART $id"
			if ($value -isnot [string] -or $value -notmatch ('^([a-f0-9]{14}|[a-f0-9]{32})\s+' + $key + '$')) { continue }
			# 用十进制字符串保留 128 位计数精度，前导零避免按有符号数解释。
			$number = [bigint]::Parse(('0' + $Matches[1]), [Globalization.NumberStyles]::AllowHexSpecifier)
			if ($id -eq '0E') { $Row[$key] = $number.ToString() }
			elseif ($number -le 255) { $Row[$key] = [int]$number }
		}
		return
	}
	# SATA 的扇区计数、主机报告错误和备用块分别保留，不能相加或当作 NVMe 字段。
	$names = @{
		'05' = @('Reallocated Sectors', 'Reallocated Sectors? Count')
		'C5' = @('Pending Sectors', 'Current Pending Sector Count')
		'C6' = @('Uncorrectable Sectors', 'Uncorrectable Sectors? Count')
		'BB' = @('Reported Errors', '(?:Reported Uncorrectable Errors?|Uncorrectable Error Count)')
		'A1' = @('Spare Blocks', '(?:Number of )?Valid Spare Blocks')
		'B4' = @('Spare Blocks', 'Unused Reserved Block Count \(Total\)')
	}
	foreach ($id in $names.Keys) {
		$value = $Item."SMART $id"
		$key, $label = $names[$id]
		if ($value -is [string] -and $value -match ('^\s*\d{1,3}\s+\d{1,3}\s+(?:\d{1,3}|---)\s+([a-f0-9]{12})\s+' + $label + '\s*$')) {
			$Row[$key] = [Convert]::ToInt64($Matches[1], 16)
		}
	}
}

function ConvertTo-Inventory($Raw, [string]$Presence, [bool]$Smart) {
	$data = @{
		libnw = [string]$Raw.libnw
		BatteryUnknown = $Presence -eq 'Unknown'
		Mainboard = Select-InventoryFields $Raw.Mainboard 'Manufacturer|Board Name|Board Version|Chipset|Serial Number|System Manufacturer|System Product|System Serial Number|Enclosure Type|BIOS Version'
		CPUID = @{}
	}
	$tables = @{
		0 = 'Version'
		1 = 'Manufacturer|Product Name|Serial Number'
		2 = 'Board Type|Manufacturer|Product Name|Version|Serial Number'
		3 = 'Asset Tag|Type|Serial Number'
		4 = 'Status|Processor Version|Processor Manufacturer|Core Count|Thread Count|Max Speed (MHz)|Processor Upgrade|Serial Number'
		17 = 'Device Size|Configured Speed (MT/s)|Speed (MT/s)|Manufacturer|Module Manufacturer|Part Number|Device Type|Device Locator|Bank Locator|Serial Number'
	}
	$data.SMBIOS = @(foreach ($item in $Raw.SMBIOS) {
		if ($null -eq $item.'Table Type') { continue }
		$keys = $tables[[int]$item.'Table Type']
		if ($keys) { Select-InventoryFields $item "Table Type|$keys" }
	})
	foreach ($cpu in $Raw.CPUID.PSObject.Properties) {
		if ($cpu.Value.Brand) {
			$data.CPUID["CPU$($data.CPUID.Count)"] = Select-InventoryFields $cpu.Value 'Brand|Cores|Logical CPUs|Socket Type|Base Clock (MHz)'
		}
	}
	$disk = 'HW Name|Vendor ID|Product ID|Size|Type|Serial Number|SSD'
	if ($Smart) {
		$data.SmartRequested = $true
		$disk += '|Health Status|Temperature (C)|Power On Time (Hours)|Power On Count|Total Host Writes'
	}
	$data.Disks = @(foreach ($item in $Raw.Disks) {
		$row = Select-InventoryFields $item $disk
		if ($Smart) { Add-InventoryDiskHealth $item $row }
		if (!$row.'Serial Number' -and $item.'Serial Number (Raw)' -is [string]) {
			$row['Serial Number'] = $item.'Serial Number (Raw)'
		}
		$row
	})
	$data.GPU = @(foreach ($item in $Raw.GPU) {
		if (!$item.NPU) { Select-InventoryFields $item 'Device|Integrated GPU|Total Memory|PCIe Max Link|Serial Number' }
	})
	$data.PCI = @(foreach ($item in $Raw.PCI) {
		if ($item.'Class Code' -like '03*') { Select-InventoryFields $item 'Class Code|Description|Vendor|Device|PCIe Max Link|BDF' }
	})
	$data.Display = @(foreach ($item in $Raw.Display) {
		if ($item.ID -or $item.'Display Name') {
			Select-InventoryFields $item 'ID|Manufacturer|Display Name|Diagonal (in)|Max Resolution|Max Refresh Rate (Hz)|Serial Number'
		}
	})
	if ($Presence -eq 'Present') {
		$data.Battery = @{}
		foreach ($p in $Raw.Battery.PSObject.Properties) {
			if ($p.Name -cmatch '^BAT\d+$') {
				$data.Battery[$p.Name] = Select-InventoryFields $p.Value 'Manufacturer|Name|Serial Number|Designed Capacity|Full Charged Capacity|Charge cycles'
			}
		}
	}
	return $data
}

function Get-InventoryArguments([bool]$Smart, [string]$Presence) {
	'--format=json','--cp=UTF8','--driver=NONE','--board','--smbios=0,1,2,3,4,17','--cpu','--gpu','--pci=03','--display'
	if ($Smart) { '--disk=hd,phys,no-vol' } else { '--disk=hd,phys,no-vol,no-smart' }
	if ($Presence -eq 'Present') { '--battery' }
}

function New-InventoryPipe([string]$Name) {
	$acl = [IO.Pipes.PipeSecurity]::new()
	# 拒绝远程连接，只允许当前账户及本机 UAC 提权账户连接这个一次性管道。
	$networkSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-2')
	$acl.AddAccessRule([IO.Pipes.PipeAccessRule]::new($networkSid, 'FullControl', 'Deny'))
	$acl.AddAccessRule([IO.Pipes.PipeAccessRule]::new([Security.Principal.WindowsIdentity]::GetCurrent().User, 'FullControl', 'Allow'))
	$acl.AddAccessRule([IO.Pipes.PipeAccessRule]::new([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'), 'Write, ReadPermissions, Synchronize', 'Allow'))
	return [IO.Pipes.NamedPipeServerStream]::new($name, 'In', 1, 'Byte', 'Asynchronous', 65536, 0, $acl)
}

function Invoke-Inventory([bool]$Smart) {
	$presence = Get-BatteryPresence
	$path = Join-Path $PSScriptRoot 'nwinfo.exe'
	if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw '未找到安全版 nwinfo.exe。' }
	$options = @(Get-InventoryArguments $Smart $presence)
	$reader = $proc = $pipe = $null
	try {
		$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
		if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
			# 已提权的 SSH 会话直接继承匿名管道，不为网络登录开放命名管道。
			$proc = [Diagnostics.Process]::new()
			$proc.StartInfo.FileName = $path
			$proc.StartInfo.WorkingDirectory = $PSScriptRoot
			$proc.StartInfo.Arguments = ($options + '--output=-') -join ' '
			$proc.StartInfo.UseShellExecute = $false
			$proc.StartInfo.CreateNoWindow = $true
			$proc.StartInfo.RedirectStandardOutput = $true
			$proc.StartInfo.StandardOutputEncoding = [Text.UTF8Encoding]::new($false,$true)
			[void]$proc.Start()
			$reader = $proc.StandardOutput
		} else {
			if ($env:SSH_CONNECTION -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0) {
				throw '无桌面采集需要管理员会话。'
			}
			$name = 'NWinfo-A4-' + [guid]::NewGuid().ToString('N')
			$pipe = New-InventoryPipe $name
			$connection = $pipe.BeginWaitForConnection($null, $null)
			$options += "--output=\\.\pipe\$name"
			$proc = Start-Process -FilePath $path -WorkingDirectory $PSScriptRoot -ArgumentList $options -Verb RunAs -WindowStyle Hidden -PassThru
			$timer = [Diagnostics.Stopwatch]::StartNew()
			while (!$connection.AsyncWaitHandle.WaitOne(150)) {
				if ($proc.HasExited -or $timer.Elapsed.TotalSeconds -ge 30) { throw '采集器没有连接本机管道，请检查版本及管理员授权。' }
			}
			$pipe.EndWaitForConnection($connection)
			$reader = [IO.StreamReader]::new($pipe, [Text.UTF8Encoding]::new($false,$true))
		}
		$read = $reader.ReadToEndAsync()
		if (!$read.Wait(120000) -or !$proc.WaitForExit(5000)) { throw '等待采集超时，已关闭管道。' }
		if ($proc.ExitCode -ne 0 -or !$read.Result) { throw '采集没有完整返回，请检查硬件访问权限。' }
		try {
			$raw = ConvertFrom-Json -InputObject $read.Result -ErrorAction Stop
			if (!$raw.libnw -or $raw.Driver -ne 'NOT FOUND') { throw '无效的采集状态' }
			$data = ConvertTo-Inventory $raw $presence $Smart
		} catch {
			# 解析错误可能包含原文，禁止转发到控制台和日志。
			throw '采集数据格式或驱动状态不符合安全版要求。'
		}
	} finally {
		$raw = $read = $null
		if ($reader) { $reader.Dispose() }
		if ($pipe) { $pipe.Dispose() }
		if ($proc) { $proc.Dispose() }
	}
	if (Test-InventoryWmi) {
		try { $data.Network = @(Get-InventoryAdapters) }
		catch { $data.NetworkUnavailable = $true }
	} else { $data.NetworkUnavailable = $true }
	return $data
}
