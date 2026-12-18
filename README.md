<br />
<div align="center">
  <img src="./docs/images/icon.png">
  <h2 align="center">NWinfo</h2>
  <div align="center">
    <img src="https://img.shields.io/github/license/a1ive/nwinfo?label=LICENSE&color=ad1453">
    <img src="https://img.shields.io/github/downloads/a1ive/nwinfo/total?label=DOWNLOADS&color=blue">
    <a href="https://deepwiki.com/a1ive/nwinfo"><img src="https://deepwiki.com/badge.svg" alt="Ask DeepWiki"></a>
  </div>
</div>
<br />

**NWinfo** is a Win32 program that allows you to obtain system and hardware information.

## Features
* Retrieves detailed information about SMBIOS, CPUID, S.M.A.R.T., PCI, SPD, EDID, and more.
* Supports exporting in JSON, YAML, and HTML formats.
* Gathers information directly without relying on WMI.

## 中文 A4 资产清单

在 Windows 10/11 x64 上完整解压专用 ZIP，双击 `asset-report.cmd`。程序会采集本机硬件，默认关闭底层驱动、SPD 和主动 SMART 探测。

- **登记归档**　选择“完整资产清单”，填写后点“保存登记”。下次在同一台电脑上打开该目录中的程序，即可继续编辑。
- **贴机箱**　选择“机箱硬件便签”，用 A4 纸按 100% 比例打印，沿黑框裁剪。常规尺寸为 90 × 60 mm。
- **已有检测文件**　用浏览器打开 [HTML 模板](./asset-report.html) 并导入 NWinfo JSON，可打印或另存 PDF。导入的数据不会写入本机登记。

[使用说明](./docs/使用说明.md) · [构建与验证](./docs/README.md#中文-a4-资产清单) · [专用构建脚本](./build-asset.ps1)

下方下载链接提供通用版，自动采集和保存登记需要专用包。

## Download

- [Latest Release](https://github.com/a1ive/nwinfo/releases/latest)
- [Nightly Build](https://nightly.link/a1ive/nwinfo/workflows/msbuild/master/NWinfo.zip)

## GUI Preview

<div align="center">
  <img src="./docs/images/demo.png">
</div>

## CLI Usage

For details, see [CLI (nwinfo)](./docs/README.md#cli-nwinfo) in the documentation.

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
