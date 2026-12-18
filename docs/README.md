<br />
<div align="center">
  <img src="./images/icon.png">
  <h2 align="center">NWinfo</h2>
  <a href="https://deepwiki.com/a1ive/nwinfo"><img src="https://deepwiki.com/badge.svg" alt="Ask DeepWiki"></a>
</div>
<br />

**NWinfo** is a Win32 program for collecting system and hardware information.

## Features

* Retrieves detailed information about SMBIOS, CPUID, S.M.A.R.T., PCI, EDID, and more.
* Supports exporting in JSON, YAML, and HTML formats.
* Gathers information directly without relying on WMI.

## Download

- Source code: https://github.com/a1ive/nwinfo  
- Latest release: [GitHub Releases](https://github.com/a1ive/nwinfo/releases)  
- Nightly build: [Direct link](https://nightly.link/a1ive/nwinfo/workflows/msbuild/master/NWinfo.zip)  
- Libraries: [Direct link](https://nightly.link/a1ive/nwinfo/workflows/msbuild/master/NWinfo%20Library.zip)  
- Github actions: [GitHub Actions](https://github.com/a1ive/nwinfo/actions/workflows/msbuild.yml)  

<div style="page-break-after: always;"></div>

## GUI (gnwinfo)

### OS Support

  Windows 7 and later

### Language Support

- English
- Chinese (Simplified)
- Chinese (Traditional)
- French
- German
- Greek
- Italian
- Japanese
- Korean
- Polish
- Portuguese (Brazil)
- Russian
- Slovenian
- Spanish
- Swedish
- Turkish

### Command-Line Options

- /debug  
  Print debug information to stdout.  

<div style="page-break-after: always;"></div>

## CLI (nwinfo)

### OS Support

  Windows XP and later

### Usage

```txt
.\nwinfo.exe OPTIONS
```

### Example Commands

```bat
.\nwinfo.exe --format=json --output=report.json --cp=UTF8 --sys --disk
```

Exports system and disk information to `report.json` in JSON format.

```bat
.\nwinfo.exe --pci=03
```

Prints information about all PCI devices in the class code `03` (Display Controllers).

```bat
.\nwinfo.exe --format=html --output=report.html --net=active,phys,ipv4
```

Exports active physical network interfaces with IPv4 addresses to `report.html` in HTML format.

<div style="page-break-after: always;"></div>

### General Options

- \-\-format=`FORMAT`  
  Specify output format.  
  `FORMAT` can be `YAML` (default), `JSON`, `LUA`, `TREE`, or `HTML`.  
- \-\-output=`FILE`  
  Write to `FILE` instead of printing to the screen.  
- \-\-cp=`CODEPAGE`  
  Set the code page of output text.  
  `CODEPAGE` can be `ANSI` or `UTF8`.  
- \-\-human  
  Display numbers in a human-readable format.  
- \-\-temp-unit=`UNIT`  
  Specify the temperature unit.  
  `UNIT` can be `C` (Celsius, default), `F` (Fahrenheit), or `K` (Kelvin).  
- \-\-bin=`FORMAT`  
  Specify binary format.  
  `FORMAT` can be `NONE` (default), `BASE64`, or `HEX`.  
- \-\-debug  
  Print debug information to stdout.  
- \-\-hide-sensitive  
  Hide sensitive data (MAC & S/N).  
- \-\-driver=`NAME`  
  Specify the driver name.  
  Available drivers are `CPUZ162`, `NwHwIo`, and `PawnIO`.  
  Use `NONE` to disable driver usage.  
  By default, the program searches for and loads drivers in the order shown above. See [Supported Drivers](#supported-drivers) for details.  

### Hardware Details

- \-\-cpu[=`FILE`]  
  Print CPUID info.  
  A driver is required to access sensors, such as temperature sensors.  
  Intel, AMD, and VIA/Zhaoxin CPUs are supported.  
  `FILE` specifies the filename of the CPUID dump.  
- \-\-net[=`FLAG,...`]  
  Print network info.  
  - `GUID`  
    Specify the network interface GUID in braces.
  - `FLAGS`  
    `ACTIVE` Exclude inactive network interfaces.  
    `PHYS`   Exclude virtual network interfaces.  
    `ETH`    Include Ethernet network interfaces.  
    `WLAN`   Include IEEE 802.11 wireless addresses.  
    `IPV4`   Show IPv4 addresses only.  
    `IPV6`   Show IPv6 addresses only.  
- \-\-board  
  Print mainboard info.  
- \-\-acpi[=`SGN`]  
  Print ACPI info.  
  A driver is required to access some ACPI tables.  
  `SGN` specifies the ACPI table signature, e.g., `FACP` (Fixed ACPI Description Table).  
- \-\-smbios[=`TYPE,...`]  
  Print SMBIOS info.  
  `TYPE` specifies the SMBIOS structure types, e.g., `2` or `2,4,17`.  
- \-\-disk[=`FLAG,..`]  
  Print disk info.  
  - `PATH`  
    Specify the disk path using `\\.\PhysicalDriveN` or `\\.\CdRomN`, replacing `N` with the device number.
  - `FLAGS`  
    `NO-SMART` Do not print disk S.M.A.R.T. info.  
    `NO-VOL`   Do not print volume info.  
    `PHYS`     Exclude virtual drives.  
    `CD`       Include CD-ROM devices.  
    `HD`       Include hard drives.  
    `NVME`     Include NVMe devices.  
    `SATA`     Include SATA devices.  
    `SCSI`     Include SCSI devices.  
    `SAS`      Include SAS devices.  
    `USB`      Include USB devices.  
- \-\-smart=`FLAG,...`  
  Specify S.M.A.R.T. features.  
  Features enabled by default:  
  `WMI`, `ADATA`, `HIDENOSMART`, `ATA`, `SAT`, `SUNPLUS`, `IODATA`, `LOGITEC`,  
  `PROLIFIC`, `USBJMICRON`, `CYPRESS`, `JMICRON`, `ASMEDIA`, `REALTEK`,  
  `MEGARAID`, `VROC`, `HIDERAID`, and `CSMIAUTO`.  
  Use `DEFAULT` to specify the above features.  
  Other features are `ADVANCED`, `HD204UI`, `MEMORY`, `RTK9220DP`,  
  `ASM1352R`, `AMDRC2`, `NOCSMI`, and `CSMIRAID`.  
- \-\-display[=`FILE`]  
  Print EDID info.  
  `FILE` specifies the filename of the EDID dump.  
- \-\-pci[=`CLASS,..`]  
  Print PCI info.  
  `CLASS` specifies PCI device class codes, e.g., `0c05` or `03,0c05`.  
- \-\-spd[=`FILE`]  
  Print DIMM SPD info.  
  A driver is required to access SPD data.  
  :warning: This option may damage the hardware.  
  `FILE` specifies the filename of the SPD dump.  
- \-\-usb  
  Print USB info.  
- \-\-battery  
  Print battery info.  
- \-\-uefi[=`FLAG,..`]  
  Print UEFI info.  
  - `FLAGS`  
    `CERT` Parse UEFI Secure Boot signature databases.  
    `MENU` Print UEFI boot menus.  
    `VARS` List all UEFI variables.  
- \-\-audio  
  Print audio devices.  
- \-\-gpu  
  Print GPU utilization and sensors (e.g. temperature).  
  GPU drivers are required to access this information.  
  NVIDIA (NVAPI), AMD (ADL2), and Intel (IGCL) are supported.  
- \-\-device[=`TYPE`]  
  Print device tree.  
  `TYPE` specifies the device type, e.g., `ACPI`, `SWD`, `PCI`, or `USB`.  
- \-\-hid
  Print Human Interface Devices (HID) info.  
- \-\-sensors[=`SRC,..`]  
  Print sensor readings.  
  `SRC` specifies the sensor provider.  
  Available providers are:  
  `LHM`, `HWINFO`, `GPU-Z`,  
  `CPU`, `DIMM`, `GPU`, `SMART`, `DISK`, `NET`, `IMC`, `INTEL`, and `ZEN`.  

### System Information

- \-\-sys  
  Print system info.  
- \-\-shares  
  Print mapped network drives and shared folders.  
- \-\-public-ip  
  Print public IP address.  
- \-\-product-policy[=`NAME`]  
  Print ProductPolicy.  
  `NAME` specifies the product policy name.  
- \-\-font  
  Print installed fonts.  
- \-\-drv-store[=`OFFLINE_PATH`]
  Print Windows driver store info.
  `OFFLINE_PATH` specifies the root directory of the offline Windows installation.

### PowerShell Script for System Diagnostics

`hw_report.ps1` is a PowerShell script that generates and displays a detailed hardware and system report using `nwinfo`.  

You might need to temporarily allow script execution by running the following command:
```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
```

<div style="page-break-after: always;"></div>

## 中文 A4 资产清单

日常操作见[使用说明](./使用说明.md)。以下步骤用于构建和验证 Windows x64 便携包。

### 从 GitHub Actions 下载便携版

推送到 `master` 后，独立工作流「资产盘点便携版」自动构建 x64 Release，也可以在 Actions 页面手动运行。在成功记录的 Artifacts 区域分别下载 `NWinfo-A4-x64-版本号.zip` 和同名 `.sha256` 文件。解压 ZIP 后运行 `asset-report.cmd`。通用版仍由原有 MSBuild 工作流生成。

云端以 `asset-version.txt` 为起点，修订号加上本工作流运行序号减一，日期取北京时间。失败的运行也占用序号，重跑同一次运行沿用修订号。云端不会回写版本文件，本地手动打包时请留意与云端版本重复。

工作流运行页面和隐私测试，解压成品核对文件与标题版本，并用模拟数据验证登记读写和 Edge 无头 PDF 导出。只上传 ZIP 和校验文件。

### 专用包构建

使用 Windows PowerShell 5.1、NuGet 和 VS 2022 Build Tools，安装 MSVC v143、ATL、MFC 和 Windows SDK 10.0.22621.0。脚本通过 `nwinfo.sln` 重建所需的 x64 Release 项目。通用版仍使用默认的 v145 工具集。

在源码根目录运行。输出目录中不能已有同名发布目录或 ZIP，以免混入旧文件。

```powershell
.\build-asset.ps1 -OutputDir '..\NWinfo-release'
```

- **产物**　输出目录包含 `NWinfo-A4-x64` 文件夹、同名 ZIP 和外部 SHA-256 校验文件。启动时会核对包内运行文件。分发时使用原始 ZIP，避免带入“登记资料”或导出的 PDF。
- **工具路径**　可用 `-MSBuild` 和 `-Nuget` 指定工具，用 `-PackageSource` 指向已备齐依赖的本地 NuGet 源。通用版打包脚本只附带独立 HTML 模板。
- **版本号**　`asset-version.txt` 记录下次打包的版本，初始值为 `1.0.0`。桌面窗口和网页标签显示 `主版本.次版本.修订号-YYYYMMDD`。日期取打包当天，成功生成 ZIP 和校验文件后修订号加一，跨日不重置。指定 `-VersionedZip` 可将版本号加入 ZIP 和校验文件名，`-BuildDate` 可指定打包日期。
- **临时构建目录**　用 `-VersionFile` 指向固定的版本文件，或在打包成功后把更新过的版本文件同步回源码目录。多个任务共用同一文件时，构建脚本独占该文件。

### 采集约束

专用版仅接受固定硬件选项、确认后的详细硬盘选项，以及传给一次性本机管道的 `--output`。已提权的启动器使用 `--output=-` 连接继承的输出管道。普通桌面用户通过 UAC 启动采集器并使用带访问控制的命名管道。直接指定磁盘文件会被拒绝。通用 CLI 的命令和输出文件语义不变。

专用版默认参数为 `--format=json --cp=UTF8 --driver=NONE --board --smbios=0,1,2,3,4,17 --cpu --gpu --pci=03 --display --disk=hd,phys,no-vol,no-smart`。电池存在才追加 `--battery`。使用 Windows 网络接口按物理网卡索引关联 IPv4 配置。产品密钥读取和 WMI 服务管理已从通用版及专用版移除。

### 验证与脱敏

在源码根目录运行 `node --test tests/asset-report.test.cjs`，验证登记、便签排版数据、打印类型切换、标题和硬盘健康规则。

Windows 上可用 PowerShell 检查模拟采集、登记读写、文件校验和 PDF 导出。以下示例沿用上面的输出目录，PDF 目标必须是新文件。

```powershell
$release = (Resolve-Path '..\NWinfo-release').Path
.\tests\asset-report.test.ps1 -PackageDir "$release\NWinfo-A4-x64" -PreviewPdf "$release\示例清单.pdf"
```

省略 `-PackageDir` 可跳过成品校验，省略 `-PreviewPdf` 可跳过 Edge 打印。自动化脚本使用模拟数据，不运行仓库编译出的程序。

| 桌面验收项 | 预期结果 |
| --- | --- |
| 窗口标题 | 版本和打包日期正确，切换打印类型时保留版本 |
| 手动保存 | 输入后不写文件，点击“保存登记”后提示成功，重新打开可继续编辑 |
| 放弃修改 | 确认放弃后，原文件的校验值和写入时间不变，重新打开仍显示原值 |
| 数据隔离 | 不同电脑分别登记，导入的 JSON 不能覆盖本机登记 |
| 打印与退出 | 便签不含登记人、序列号或网络配置，正常退出后清理本次预览会话 |

示例和截图使用虚构的资产编号、型号和人员信息。网络测试使用文档保留地址和模拟 MAC。记录验收结果时只写版本、操作和结果，省略主机名、设备标识、登录名及内部路径。

## Supported Hardware

### CPU

| Vendor | CPUID | Temperature | Voltage | Power | Clock |
|--------|-------|-------------|---------|-------|-------|
| Intel         | ✅ | ✅ | ✅ | ✅ | ✅ |
| AMD           | ✅ | ✅ | ✅ | ✅ | ✅ |
| VIA / Zhaoxin | ✅ | ✅ | ❌ | ❌ | ❌ |

### GPU / NPU

| Vendor | API | GPU Usage | VRAM | Temperature | Power | Frequency | Voltage | Fan Speed |
|--------|-----|-----------|------|-------------|-------|-----------|---------|-----------|
| NVIDIA      | NVAPI  | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| AMD         | ADL2   | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Intel       | IGCL   | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Generic NPU | DXCore | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| Generic GPU | D3D    | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ⚠️ |

Notes:
 * `VRAM` refers to the dedicated video memory only.
 * `Frequency` refers to the GPU core frequency.
 * `Power` refers to the board power draw.

### Memory Module SPD / IMC

- SMBus: Intel PCH, PIIX4 / AMD SB / Hygon
- Memory Module: SDR, DDR, DDR2, DDR3, DDR4, DDR5
- Thermal Sensor: DDR4, DDR5
- IMC: Intel Core 2nd Gen and later / AMD Zen and later

### HDD / SSD S.M.A.R.T.

NWinfo uses [libcdi](https://github.com/a1ive/libcdi) to access S.M.A.R.T. data.

`libcdi` is a dynamic library based on [CrystalDiskInfo](https://crystalmark.info/en/software/crystaldiskinfo/).

Note: NVMe requires Windows 10 or later.

<div style="page-break-after: always;"></div>

## Supported Sensor Providers

The `--sensors[=SRC,..]` option reads sensor data from the following providers. If `SRC` is omitted, NWinfo tries all providers and prints the ones that initialize successfully.

| Provider | Source | Notes |
|----------|--------|-------|
| `LHM`    | LibreHardwareMonitor | Uses `liblhm.dll` and `LibreHardwareMonitorLib.dll` to enumerate LibreHardwareMonitor sensors. |
| `HWINFO` | HWiNFO shared memory | Requires HWiNFO to be running with sensor shared memory available. |
| `GPU-Z`  | GPU-Z shared memory | Requires GPU-Z to be running. |
| `CPU`    | Built-in CPU provider | Reports CPU utilization, frequency, and MSR-based CPU readings. A driver is required for MSR sensors. |
| `DIMM`   | Built-in memory provider | Reports memory usage and DIMM thermal sensors when available. A driver is required for SMBus thermal sensors. |
| `GPU`    | Built-in GPU provider | Reports GPU utilization, memory usage, temperature, power, clocks, voltage, and fan speed through supported GPU APIs. |
| `SMART`  | Built-in S.M.A.R.T. provider | Reports disk health, temperature, lifetime/wear, and related S.M.A.R.T. data through `libcdi`. |
| `DISK`   | Built-in disk I/O provider | Reports disk throughput, IOPS, latency, utilization, queue depth, and counters. |
| `NET`    | Built-in network provider | Reports network throughput, total traffic, link speed, and WLAN signal quality. |
| `IMC`    | Built-in memory controller provider | Reports integrated memory controller data for supported Intel and AMD platforms. A driver is required. |
| `INTEL`  | Built-in Intel platform provider | Reports Intel-specific MCH, PCH, and MSR sensor data. A driver is required. |
| `ZEN`    | Built-in AMD Zen provider | Reports AMD Zen SMU/SMN sensor data. A driver is required. |

<div style="page-break-after: always;"></div>

## Supported Drivers

The program searches for and loads drivers in the following order: **CPUZ162 -> NwHwIo -> PawnIO**.

| Driver  | Bundled   | CPU Sensor | SPD | IMC |
|---------|-----------|------------|-----|-----|
| PawnIO  | ✅Full    | ✅ | ✅ | ✅ |
| NwHwIo  | ✅Lite    | ✅ | ✅ | ✅ |
| CPUZ162 | ❌        | ✅ | ✅ | ✅ |

**Note:** The program can still run normally without a driver, but some hardware information may not be accessible.

### PawnIO Driver Installation

PawnIO driver requires Windows (x64) 10 1809 or later.

Install the PawnIO driver silently using the following command:

```bat
.\PawnIOSetup.exe -install -silent
```

Uninstall the PawnIO driver silently using the following command:
```bat
.\PawnIOSetup.exe -uninstall -silent
```

Delete the PawnIO driver from the Windows DriverStore:
```bat
REM Find the <OEMXXX.inf> name of the PawnIO driver
pnputil /enum-drivers
REM Delete the driver (replace oemXXX.inf with the name identified in the previous step)
pnputil /delete-driver <oemXXX.inf> /uninstall
```

<div style="page-break-after: always;"></div>

## File List

This section describes all files included in the final release package.

| File Name | Category | Description |
|-----------|----------|-------------|
| `nwinfo.exe` | Executable | Main executable (x64) |
| `nwinfox86.exe` | Executable | Main executable (x86) |
| `gnwinfo.exe` | Executable | GUI executable (x64) |
| `gnwinfox86.exe` | Executable | GUI executable (x86) |
| `libcdi.dll` | Library | S.M.A.R.T. data access library (x64) |
| `libcdix86.dll` | Library | S.M.A.R.T. data access library (x86) |
| `hw_report.ps1` | Script | Example PowerShell script |
| `asset-report.cmd` | 脚本 | 专用包的 Windows 采集和打印入口 |
| `asset-save.ps1` | 脚本 | 手动保存和读取本机登记、导出 PDF、识别 U 盘 |
| `asset-report.html` | 模板 | 离线导入 NWinfo JSON，打印 A4 资产清单或可裁剪的机箱硬件便签 |
| `gnwinfo.ini` | Configuration | Configuration file for the GUI |
| `pci.ids` | Database | PCI database |
| `usb.ids` | Database | USB database |
| `jep106.ids` | Database | JEDEC memory module vendor database |
| `PawnIOSetup.exe` | Driver | PawnIO driver installer (x64) |
| `IntelMCHBAR.bin` | PawnIO Module | Intel MCHBAR module for the PawnIO driver |
| `IntelMSR.bin` | PawnIO Module | Intel MSR module for the PawnIO driver |
| `IntelPCHThermal.bin` | PawnIO Module | Intel PCH Thermal module for the PawnIO driver |
| `AMDFamily0F.bin` | PawnIO Module | AMD K8 MSR module for the PawnIO driver |
| `AMDFamily10.bin` | PawnIO Module | AMD K10 MSR module for the PawnIO driver |
| `AMDFamily17.bin` | PawnIO Module | AMD Zen MSR module for the PawnIO driver |
| `RyzenSMU.bin` | PawnIO Module | AMD Ryzen SMU module for the PawnIO driver |
| `SmbusPIIX4.bin` | PawnIO Module | PIIX4 SMBus module for the PawnIO driver |
| `SmbusI801.bin` | PawnIO Module | I801 SMBus module for the PawnIO driver |
| `LpcIO.bin` | PawnIO Module | LPC I/O module for the PawnIO driver |
| `ZhaoxinMSR.bin` | PawnIO Module | Zhaoxin MSR module for the PawnIO driver |

<div style="page-break-after: always;"></div>

## Licenses & Credits

This project is licensed under the [Unlicense](https://unlicense.org/) license.

* [libcpuid](https://libcpuid.sourceforge.net)
* [CrystalDiskInfo](https://github.com/hiyohiyo/CrystalDiskInfo)
* [Nuklear](https://github.com/Immediate-Mode-UI/Nuklear)
* [stb](https://github.com/nothings/stb)
* [optparse](https://github.com/skeeto/optparse)
* [hwdata](https://github.com/vcrhonek/hwdata)
* [PawnIO](https://pawnio.eu/)
* [Paper Icon Theme](https://github.com/snwh/paper-icon-theme)
