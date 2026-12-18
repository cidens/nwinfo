# SPDX-License-Identifier: Unlicense

. (Join-Path $PSScriptRoot 'asset-save.ps1')

function Remove-PreviewSession($Lease) {
	$profile = [IO.Path]::ChangeExtension($Lease.Name, $null)
	try {
		if ([IO.Directory]::Exists($profile)) {
			if ([IO.File]::GetAttributes($profile) -band [IO.FileAttributes]::ReparsePoint) { return }
			# WebView2 关闭后子进程可能仍在释放句柄。
			for ($i=0; $i -lt 12; $i++) {
				try { [IO.Directory]::Delete($profile, $true); break }
				catch { Start-Sleep -Milliseconds 200 }
			}
		}
	} finally {
		$Lease.Dispose()
		if (![IO.Directory]::Exists($profile)) {
			try { [IO.File]::Delete($Lease.Name) } catch {}
		} else { Write-Warning '预览配置尚被占用，下次启动时将重试清理。' }
	}
}

function Clear-OldPreviews([string]$Root) {
	if (![IO.Directory]::Exists($Root)) { return }
	if ([IO.File]::GetAttributes($Root) -band [IO.FileAttributes]::ReparsePoint) { throw '预览目录不能是链接。' }
	foreach ($lock in [IO.Directory]::EnumerateFiles($Root, '*.lock')) {
		if ([IO.Path]::GetFileName($lock) -cnotmatch '^[a-f0-9]{32}\.lock$') { continue }
		try { $lease = [IO.File]::Open($lock, 'Open', 'ReadWrite', 'None') }
		catch { continue } # 其他仍在运行的预览独占自己的锁。
		Remove-PreviewSession $lease
	}
}

function Wait-PreviewTask($Task, [int]$Timeout = 30) {
	$timer = [Diagnostics.Stopwatch]::StartNew()
	while (!$Task.IsCompleted) {
		if ($timer.Elapsed.TotalSeconds -ge $Timeout) { throw '等待 WebView2 超时。' }
		[Windows.Forms.Application]::DoEvents()
		Start-Sleep -Milliseconds 15
	}
	$Task.GetAwaiter().GetResult()
}

function Show-Inventory([hashtable]$Data, [string]$ProfileRoot, [string]$Pdf) {
	[Windows.Forms.Application]::EnableVisualStyles()
	$lib = Join-Path $PSScriptRoot 'WebView2'
	$oldPath = $env:PATH
	$env:PATH = "$lib;$env:PATH"
	[void][IO.Directory]::CreateDirectory($ProfileRoot)
	$id = [guid]::NewGuid().ToString('N')
	$profile = Join-Path $ProfileRoot $id
	$lease = [IO.File]::Open("$profile.lock", 'CreateNew', 'ReadWrite', 'None')
	$form = $view = $null
	try {
		if ($Pdf -and (![Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or $env:SSH_CONNECTION)) {
			Export-InventoryPdf $Data $profile $Pdf
			return
		}
		foreach ($assembly in 'Core','WinForms') {
			[void][Reflection.Assembly]::LoadFrom((Join-Path $lib "Microsoft.Web.WebView2.$assembly.dll"))
		}
		$form = [Windows.Forms.Form]::new()
		$template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'asset-report.html'))
		$form.Text = [regex]::Match($template,'<title>([^<]+)</title>').Groups[1].Value
		$form.Width = 1050
		$form.Height = 900
		$form.StartPosition = 'CenterScreen'
		$view = [Microsoft.Web.WebView2.WinForms.WebView2]::new()
		$view.Dock = 'Fill'
		$props = [Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties]::new()
		$props.UserDataFolder = $profile
		$props.IsInPrivateModeEnabled = $true
		$view.CreationProperties = $props
		$form.Controls.Add($view)
		[void]$form.Handle
		[void]$view.Handle
		[void](Wait-PreviewTask ($view.EnsureCoreWebView2Async($null)))
		$core = $view.CoreWebView2
		$settings = $core.Settings
		$settings.AreHostObjectsAllowed = $false
		$settings.AreDevToolsEnabled = $false
		$settings.AreDefaultContextMenusEnabled = $false
		$settings.IsGeneralAutofillEnabled = $false
		$settings.IsPasswordAutosaveEnabled = $false
		$settings.IsStatusBarEnabled = $false
		$settings.IsZoomControlEnabled = $true
		$view.AllowExternalDrop = $false
		$state = @{ phase = 'loading'; started = $false; saving = $false; request = $null }
		# WebView2 消息回调返回后再启动对话框，避免嵌套消息循环使预览失去响应。
		$saveAction = [Action]{
			try { Invoke-InventorySave $form $core $state.request }
			finally { $state.saving = $false }
		}
		if (!$Pdf) {
			try {
				$machine = [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography','MachineGuid',$null)
				$path = Get-RegistrationPath $PSScriptRoot $machine $Data.Mainboard.'Serial Number'
				$Data.Registration = Read-Registration $path
				$state.path = $path
			} catch { $Data.RegistrationError = $true }
		}
		$form.add_FormClosing({
			param($sender, $e)
			if ($state.saving) { $e.Cancel = $true; return }
			if ($state.dirty) {
				$answer = [Windows.Forms.MessageBox]::Show($form,'登记信息未保存。仍要关闭并放弃本次修改吗？',
					'未保存的登记','YesNo','Warning','Button2')
				$e.Cancel = $answer -ne 'Yes'
			}
		})
		$core.add_NavigationStarting({
			param($sender, $e)
			if ($state.started -or $state.phase -ne 'loading' -or
				($e.Uri -cne 'about:blank' -and $e.Uri -cne $state.templateUri)) {
				$e.Cancel = $true
				return
			}
			$state.started = $true
			$state.templateUri = $null
		})
		$core.add_NavigationCompleted({
			param($sender, $e)
			if (!$e.IsSuccess -and $state.phase -eq 'loading') { $state.phase = 'failed' }
		})
		$core.add_NewWindowRequested({ param($sender,$e) $e.Handled = $true })
		$core.add_DownloadStarting({ param($sender,$e) $e.Cancel = $true })
		$core.add_PermissionRequested({ param($sender,$e) $e.State = 'Deny' })
		$core.add_WebMessageReceived({
			param($sender, $e)
			if ($e.Source -ne 'about:blank') { return }
			try { $command = $e.TryGetWebMessageAsString() } catch { return }
			if ($state.phase -eq 'rendered') {
				if ($state.saving -or !$form.Visible) { return }
				if ($command -cin 'registrationDirty','registrationClean') {
					$state.dirty = $command -ceq 'registrationDirty'
				} elseif ($state.path -and $command.StartsWith('saveRegistration:')) {
					Invoke-RegistrationSave $state $core $command.Substring('saveRegistration:'.Length)
				} elseif ($command -cin 'savePdf','saveUsb','savePdfSticker','saveUsbSticker') {
					$state.saving = $true
					$state.request = $command
					[void]$form.BeginInvoke($saveAction)
				}
				return
			}
			switch -CaseSensitive ($command) {
				'ready' { if ($state.phase -eq 'loading') { $state.phase = 'ready' } }
				'rendered' { if ($state.phase -eq 'sent') { $state.phase = 'rendered' } }
				'failed' { $state.phase = 'failed' }
			}
		})
		# NavigateToString 在部分运行时以 data URI 发起导航，文档来源仍为 about:blank。
		# 只放行这份空白模板的首次加载，设备信息稍后通过消息发送。
		$state.templateUri = 'data:text/html;charset=utf-8;base64,' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($template))
		$core.NavigateToString($template)
		$timer = [Diagnostics.Stopwatch]::StartNew()
		while ($state.phase -ne 'rendered') {
			if ($timer.Elapsed.TotalSeconds -gt 30 -or $state.phase -eq 'failed') { throw '本地清单未能正常加载。' }
			if ($state.phase -eq 'ready') {
				$state.phase = 'sent'
				$core.PostWebMessageAsJson((ConvertTo-Json -InputObject $Data -Depth 8 -Compress))
				$Data.Clear()
			}
			[Windows.Forms.Application]::DoEvents()
			Start-Sleep -Milliseconds 15
		}
		if ($Pdf) {
			$settings.IsWebMessageEnabled = $false
			$saved = Save-InventoryPdf $core $Pdf $null
			Write-Output "PDF 已保存到 $saved"
		} else {
			[void]$form.ShowDialog()
		}
	} finally {
		if ($view) { $view.Dispose() }
		if ($form) { $form.Dispose() }
		$env:PATH = $oldPath
		Remove-PreviewSession $lease
	}
}

# SSH 的会话 0 没有 WebView2 所需的交互窗口。仅在显式要求 PDF 时启动隔离的无头 Edge。
# 只绑定本机回环，随机地址仅供一次读取，不在命令行、文件或日志中传递报告。
function Export-InventoryPdf([hashtable]$Data, [string]$Profile, [string]$Pdf) {
	$edge = @([Environment]::GetFolderPath('ProgramFilesX86'), [Environment]::GetFolderPath('ProgramFiles')) |
		ForEach-Object { Join-Path $_ 'Microsoft\Edge\Application\msedge.exe' } |
		Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
	if (!$edge) { throw '无桌面 PDF 导出需要 Microsoft Edge。' }
	[void][IO.Directory]::CreateDirectory($Profile)
	$target = Join-Path $Profile 'print.pdf'
	$template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'asset-report.html'))
	$encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Data -Depth 8 -Compress)))
	$Data.Clear()
	$script = '<script>loadReport(JSON.parse(new TextDecoder().decode(Uint8Array.from(atob("' + $encoded + '"),c=>c.charCodeAt(0)))),"采集");document.currentScript.remove()</script>'
	$content = [Text.Encoding]::UTF8.GetBytes($template.Replace('</body>', $script+'</body>'))
	$script = $encoded = $null
	$server = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
	$proc = $null
	try {
		$server.ExclusiveAddressUse = $true
		$server.Start(1)
		$endpoint = $server.LocalEndpoint.ToString()
		$page = '/' + [guid]::NewGuid().ToString('N')
		$opts = @('--headless','--no-first-run','--inprivate','--disable-background-networking','--disable-extensions',
			'--disable-component-update','--no-proxy-server','--no-pdf-header-footer',
			('--user-data-dir="' + (Join-Path $Profile 'Edge') + '"'),('--print-to-pdf="' + $target + '"'),"http://$endpoint$page")
		$proc = Start-Process -FilePath $edge -ArgumentList $opts -WindowStyle Hidden -PassThru
		$timer = [Diagnostics.Stopwatch]::StartNew()
		while ($true) {
			if ($proc.HasExited -or $timer.Elapsed.TotalSeconds -gt 30) { throw '无头预览连接失败。' }
			if (!$server.Pending()) { Start-Sleep -Milliseconds 50; continue }
			$client = $server.AcceptTcpClient()
			try {
				$client.ReceiveTimeout = 2000
				$client.SendTimeout = 3000
				$stream = $client.GetStream()
				$buffer = [byte[]]::new(8192)
				# Edge 会预先建立空连接。只接受完整请求，单条连接超时后继续等，保留总时限。
				$n = 0
				$request = ''
				$end = [Environment]::NewLine * 2
				while ($n -lt $buffer.Length -and $timer.Elapsed.TotalSeconds -lt 30) {
					try { $len = $stream.Read($buffer, $n, $buffer.Length-$n) }
					catch [IO.IOException] { break }
					if (!$len) { break }
					$n += $len
					$request = [Text.Encoding]::ASCII.GetString($buffer, 0, $n)
					if ($request.Contains($end)) { break }
				}
				if (!$request.Contains($end)) { continue }
				$lines = $request -split [Environment]::NewLine
				if ($lines[0] -cne "GET $page HTTP/1.1" -or $lines -notcontains "Host: $endpoint") { continue }
				$server.Stop()
				$header = @('HTTP/1.1 200 OK','Content-Type: text/html; charset=utf-8','Cache-Control: no-store',
					'Referrer-Policy: no-referrer','X-Frame-Options: DENY','Connection: close',"Content-Length: $($content.Length)",'','')
				$bytes = [Text.Encoding]::ASCII.GetBytes(($header -join [Environment]::NewLine))
				$stream.Write($bytes,0,$bytes.Length)
				$stream.Write($content,0,$content.Length)
				break
			} finally { $client.Dispose() }
		}
		$content = $null
		if (!$proc.WaitForExit(60000) -or $proc.ExitCode -ne 0 -or !(Test-Path -LiteralPath $target) -or
			(Get-Item -LiteralPath $target).Length -lt 1000) { throw '无头打印失败。' }
		[IO.File]::Copy($target, $Pdf, $false)
		Write-Output "PDF 已保存到 $Pdf"
	} finally {
		$server.Stop()
		if ($proc) {
			# 仅回收本次新建的隔离无头进程，绝不按进程名结束用户打开的浏览器。
			try { if (!$proc.WaitForExit(1500)) { $proc.Kill(); [void]$proc.WaitForExit(3000) } }
			catch { Write-Warning '无头预览仍在退出，下次启动将重试清理。' }
			$proc.Dispose()
		}
	}
}
