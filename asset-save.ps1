# SPDX-License-Identifier: Unlicense
# 路径由宿主决定。只用系统标识和采集到的主板序列号分隔电脑，不使用可编辑的字段。
function Get-RegistrationPath([string]$Root, [guid]$MachineId, [string]$Board) {
	if ($MachineId -eq [guid]::Empty) { throw '无法识别本机。' }
	$sha = [Security.Cryptography.SHA256]::Create()
	try {
		$bytes = [Text.Encoding]::UTF8.GetBytes("$MachineId|$Board")
		$key = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
	} finally { $sha.Dispose() }
	return [IO.Path]::Combine($Root,'登记资料',"$key.json")
}

function ConvertFrom-Registration([string]$Json) {
	if ($Json.Length -gt 16384 -or !$Json.TrimStart().StartsWith('{')) { throw '登记资料格式不正确。' }
	$limits = @{ asset=64; date=10; department=64; place=80; kind=256; user=40; model=512; serial=256; notes=400 }
	$values = ConvertFrom-Json -InputObject $Json -ErrorAction Stop
	$result = @{}
	foreach ($field in $values.PSObject.Properties) {
		$name = $field.Name
		if ($name -cnotin $limits.Keys -or $field.Value -isnot [string] -or $field.Value.Length -gt $limits[$name]) {
			throw '登记字段或长度不正确。'
		}
		$result[$name] = $field.Value
	}
	return $result
}

function Read-Registration([string]$Path) {
	$dir = [IO.Path]::GetDirectoryName($Path)
	if ([IO.Directory]::Exists($dir) -and ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint)) {
		throw '登记目录不能是链接。'
	}
	if (![IO.File]::Exists($Path)) { return @{} }
	$file = [IO.FileInfo]::new($Path)
	if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -gt 65536) {
		throw '登记文件异常。'
	}
	return ConvertFrom-Registration ([IO.File]::ReadAllText($Path,[Text.UTF8Encoding]::new($false,$true)))
}

function Write-Registration([string]$Path, [string]$Json) {
	$fields = ConvertFrom-Registration $Json
	$dir = [IO.Path]::GetDirectoryName($Path)
	[void][IO.Directory]::CreateDirectory($dir)
	# 替换前检查原文件，避免覆盖损坏的资料。写入中断时保留上一版。
	[void](Read-Registration $Path)
	$tmp = Join-Path $dir ([guid]::NewGuid().ToString('N') + '.tmp')
	$stream = [IO.File]::Open($tmp,'CreateNew','Write','None')
	try {
		try {
			$bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $fields -Compress))
			$stream.Write($bytes,0,$bytes.Length)
			$stream.Flush($true)
		} finally { $stream.Dispose() }
		if ([IO.File]::Exists($Path)) { [IO.File]::Replace($tmp,$Path,[NullString]::Value) }
		else { [IO.File]::Move($tmp,$Path) }
	} finally {
		if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
	}
}

function Invoke-RegistrationSave($State, $Core, [string]$Json) {
	$reply = @{ type='registrationResult'; error=$false }
	try {
		Write-Registration $State.path $Json
		$State.dirty = $false
	} catch { $reply.error = $true }
	$Core.PostWebMessageAsJson((ConvertTo-Json -InputObject $reply -Compress))
}

# PDF 保存只接受宿主对话框选定的路径，页面不接触文件系统。
function Test-InventoryPdfPath([string]$Path) {
	if ($Path -notmatch '^[A-Za-z]:\\' -or $Path.Substring(2).Contains(':') -or [IO.Path]::GetExtension($Path) -ine '.pdf') { return $false }
	return [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -in 'Fixed','Removable' -and
		[IO.Directory]::Exists([IO.Path]::GetDirectoryName($Path)) -and ![IO.Directory]::Exists($Path) -and ![IO.File]::Exists($Path)
}

function Get-InventoryPdfName([bool]$Sticker = $false) {
	$pc = [Environment]::MachineName -replace '[\\/:*?"<>|]', '_'
	$title = if ($Sticker) { '机箱便签' } else { '资产清单' }
	return "$pc-$(Get-Date -Format 'yyyy-MM-dd')-$title.pdf"
}

function Get-InventoryUsbVolumes {
	# 按 USB 总线和分区识别，避免将本地硬盘或映射盘误当作 U 盘。
	if (!(Test-InventoryWmi)) { throw '系统存储查询不可用，请使用“保存 PDF”手动选择盘符。' }
	try {
		$disks = @(Get-Disk -ErrorAction Stop | Where-Object {
			$_.BusType -eq 'USB' -and !$_.IsBoot -and !$_.IsSystem -and !$_.IsOffline -and !$_.IsReadOnly
		})
		foreach ($disk in $disks) {
			foreach ($part in Get-Partition -DiskNumber $disk.Number -ErrorAction Stop) {
				if ($part.DriveLetter -notmatch '^[A-Z]$' -or $part.IsHidden -or $part.IsReadOnly -or $part.IsOffline -or
					$part.IsSystem -or $part.IsBoot -or $part.Type -in 'System','Reserved','Recovery' -or
					$part.GptType -eq '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' -or [int]$part.MbrType -eq 239) { continue }
				$id = $part.AccessPaths | Where-Object { $_.StartsWith('\\?\Volume{') } | Select-Object -First 1
				$drive = [IO.DriveInfo]::new("$($part.DriveLetter):\")
				if (!$id -or !$drive.IsReady -or $drive.DriveType -notin 'Fixed','Removable') { continue }
				[pscustomobject]@{
					Root = $drive.Name
					Id = $id
					Label = '{0}    {1}    可用 {2:N2} GB' -f $drive.Name,$drive.VolumeLabel,($drive.AvailableFreeSpace / 1GB)
				}
			}
		}
	} catch { throw '无法识别 USB 存储设备，请重新插入，或使用“保存 PDF”手动选择盘符。' }
}

function Select-InventoryUsb($Owner, [array]$Volumes, [string]$Name, [bool]$Sticker) {
	if (!$Volumes.Count) { throw '未找到可用的 U 盘。请插入后重试，或使用“保存 PDF”手动选择位置。' }
	$dialog = [Windows.Forms.Form]::new()
	try {
		$dialog.Text = '保存到 U 盘'
		$dialog.Font = [Drawing.Font]::new('Microsoft YaHei UI', 10)
		$dialog.StartPosition = 'CenterParent'
		$dialog.FormBorderStyle = 'FixedDialog'
		$dialog.MinimizeBox = $dialog.MaximizeBox = $dialog.ShowInTaskbar = $false
		$dialog.ClientSize = [Drawing.Size]::new(482,195)
		$label = [Windows.Forms.Label]::new()
		$label.Text = if ($Sticker) { '便签含资产编号和硬件配置，请确认目标盘符。' } else { '清单含设备序列号和内网地址，请确认目标盘符。' }
		$label.SetBounds(20,16,440,26)
		$list = [Windows.Forms.ComboBox]::new()
		$list.DropDownStyle = 'DropDownList'
		$list.SetBounds(20,48,442,32)
		foreach ($v in $Volumes) { [void]$list.Items.Add($v.Label) }
		$hint = [Windows.Forms.Label]::new()
		$hint.Text = "保存到根目录，重名时自动编号。$([Environment]::NewLine)$Name"
		$hint.SetBounds(20,86,442,50)
		$ok = [Windows.Forms.Button]::new()
		$ok.Text = '保存'
		$ok.SetBounds(254,142,100,35)
		$ok.DialogResult = 'OK'
		$ok.Enabled = $false
		$cancel = [Windows.Forms.Button]::new()
		$cancel.Text = '取消'
		$cancel.SetBounds(362,142,100,35)
		$cancel.DialogResult = 'Cancel'
		$dialog.Controls.AddRange(@($label,$list,$hint,$ok,$cancel))
		$dialog.AcceptButton = $ok
		$dialog.CancelButton = $cancel
		$list.add_SelectedIndexChanged({ $ok.Enabled = $list.SelectedIndex -ge 0 })
		if ($Volumes.Count -eq 1) { $list.SelectedIndex = 0 }
		if ($dialog.ShowDialog($Owner) -eq 'OK' -and $list.SelectedIndex -ge 0) { return $Volumes[$list.SelectedIndex] }
	} finally { $dialog.Dispose() }
}

function Select-InventoryPdf($Owner, [string]$Name, [bool]$Sticker) {
	$dialog = [Windows.Forms.SaveFileDialog]::new()
	try {
		$dialog.Title = if ($Sticker) { '保存机箱便签 PDF' } else { '保存资产清单 PDF' }
		$dialog.Filter = 'PDF 文件 (*.pdf)|*.pdf'
		$dialog.DefaultExt = 'pdf'
		$dialog.FileName = $Name
		$dialog.RestoreDirectory = $true
		$dialog.OverwritePrompt = $false
		while ($dialog.ShowDialog($Owner) -eq 'OK') {
			if (Test-InventoryPdfPath $dialog.FileName) { return $dialog.FileName }
			[void][Windows.Forms.MessageBox]::Show($Owner,'请在本地磁盘或 U 盘中选择尚不存在的 PDF 文件。已有文件不会被覆盖。','请选择新的文件名','OK','Information')
		}
	} finally { $dialog.Dispose() }
}

function Get-UsbPdfPath($Volume, [string]$Name) {
	# 生成 PDF 期间可能拔盘或换盘，写入前同时复核盘符和卷标识。
	$current = @(Get-InventoryUsbVolumes | Where-Object { $_.Root -eq $Volume.Root -and $_.Id -eq $Volume.Id })
	if (!$current.Count) { throw 'U 盘已移除或更换，未保存。请重新选择 U 盘。' }
	$base = [IO.Path]::GetFileNameWithoutExtension($Name)
	$path = [IO.Path]::Combine($Volume.Root,$Name)
	for ($i=2; [IO.File]::Exists($path) -or [IO.Directory]::Exists($path); $i++) {
		$path = [IO.Path]::Combine($Volume.Root, "$base ($i).pdf")
	}
	return $path
}

function Write-InventoryPdf([IO.Stream]$Stream, [string]$Path) {
	if (!(Test-InventoryPdfPath $Path)) { throw '目标文件已存在或保存位置不可用，请重新选择。' }
	# 同目录内写完并刷新后改名，禁止覆盖已有报告。
	$temp = [IO.Path]::Combine([IO.Path]::GetDirectoryName($Path), [IO.Path]::GetRandomFileName())
	$file = [IO.File]::Open($temp,'CreateNew','Write','None')
	try {
		try {
			$Stream.CopyTo($file)
			if (!$file.Length) { throw '没有生成 PDF 内容。' }
			$file.Flush($true)
		} finally { $file.Dispose() }
		[IO.File]::Move($temp,$Path)
	} finally {
		if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
	}
}

function Save-InventoryPdf($Core, [string]$Path, $Volume) {
	$print = $Core.Environment.CreatePrintSettings()
	$print.PageWidth = 210 / 25.4
	$print.PageHeight = 297 / 25.4
	$print.ShouldPrintHeaderAndFooter = $false
	$print.ShouldPrintBackgrounds = $true
	$stream = Wait-PreviewTask ($Core.PrintToPdfStreamAsync($print)) 60
	if (!$stream) { throw '未能生成 PDF，请关闭打印预览后重试。' }
	try {
		if ($Volume) { $Path = Get-UsbPdfPath $Volume $Path }
		Write-InventoryPdf $stream $Path
		return $Path
	} finally { $stream.Dispose() }
}

function Invoke-InventorySave($Owner, $Core, [string]$Command) {
	$reply = @{ type='saveResult'; error=$false; message='已取消保存，仍可继续编辑。' }
	try {
		$sticker = $Command -cin 'savePdfSticker','saveUsbSticker'
		$name = Get-InventoryPdfName $sticker
		$volume = $null
		if ($Command -cin 'saveUsb','saveUsbSticker') {
			$volume = Select-InventoryUsb $Owner @(Get-InventoryUsbVolumes | Sort-Object Root) $name $sticker
			if (!$volume) { return }
			$path = $name
		} elseif ($Command -cin 'savePdf','savePdfSticker') {
			$path = Select-InventoryPdf $Owner $name $sticker
			if (!$path) { return }
		} else { return }
		$Core.PostWebMessageAsJson('{"type":"saving"}')
		$saved = Save-InventoryPdf $Core $path $volume
		$reply.message = "PDF 已保存到 $saved"
	} catch {
		$reply.error = $true
		$reply.message = if ($_.Exception -is [Management.Automation.RuntimeException] -and $_.Exception.WasThrownFromThrowStatement) {
			$_.Exception.Message
		} else { '保存失败，请检查目标盘连接、剩余空间和写入权限后重试。' }
	} finally {
		$Core.PostWebMessageAsJson((ConvertTo-Json -InputObject $reply -Compress))
	}
}
