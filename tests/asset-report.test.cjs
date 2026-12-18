// SPDX-License-Identifier: Unlicense
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const read = name => fs.readFileSync(path.join(__dirname, "..", name), "utf8");
const template = read("asset-report.html");
const logic = template.match(/<script id="inventory">([\s\S]*?)<\/script>/)[1];
const inventory = vm.runInNewContext(logic + "\ninventory");

test("专版入口固定关闭驱动，默认跳过 SMART，原始数据不落地", () => {
	const ps = read("asset-inventory.ps1");
	assert.match(ps, /--driver=NONE/);
	assert.match(ps, /--disk=hd,phys,no-vol,no-smart/);
	assert.match(ps, /--smbios=0,1,2,3,4,17/);
	assert.doesNotMatch(ps, /'--(?:sys|net|public-ip|spd)\b/);
	assert.match(ps, /NamedPipeServerStream/);
	assert.match(ps, /RedirectStandardOutput = \$true/);
	assert.match(ps, /S-1-5-2/);
	assert.match(read("nwinfo.c"), /GetFileType\(GetStdHandle\(STD_OUTPUT_HANDLE\)\) == FILE_TYPE_PIPE/);
	assert.match(read("libnw/libnw.c"), /NW_DISK_NO_SMART\) \? NULL : cdi_create_smart\(\)/);
	assert.doesNotMatch(ps + template, /hardware\.json|NWINFO_DATA|WriteAllText|ToBase64String|localStorage/);
	assert.match(template, /default-src 'none'/);
});

test("系统密钥和服务修改功能已移除，CI 不再采集或发布本机报告", () => {
	assert.doesNotMatch(read("libnw/sys.c"), /ProductKey|DigitalProductId|Product Key/i);
	assert.match(read("libnw/utils.c"), /memcmp\(tmp.hdr.Signature, "MSDM"/);
	assert.match(read("libnw/acpi.c"), /dwSignature == ACPI_SIG\('M', 'S', 'D', 'M'\)/);
	assert.doesNotMatch(read("libcdi/DnpService.h") + read("libcdi/AtaSmart.cpp"), /StartService\(|config Winmgmt|ChangeServiceConfig|EasyStart\(/i);
	for (const file of ["libcdi/AtaSmart.cpp","libcdi/SlotSpeedGetter.cpp","libcdi/Priscilla/OsInfoFx.cpp"])
		assert.match(read(file), /IsWmiRunning\(\)/);
	assert.doesNotMatch(read(".github/workflows/msbuild.yml"), /report\.json|--public-ip|--spd\b|nwinfo\.exe\s+--/i);
});

test("整机与主板序列号分开，使用主板而非子板，忽略空插槽与 OEM 占位符", () => {
	const r = inventory({SMBIOS: [
		{"Table Type": 1, "Product Name": "测试机", "Serial Number": "DEMO-PC"},
		{"Table Type": 2, "Board Type": "Daughter Board", "Product Name": "子板"},
		{"Table Type": 2, "Board Type": "Motherboard", "Product Name": "主板型号", "Serial Number": "DEMO-BOARD"},
		{"Table Type": 3, Type: "Notebook", "Asset Tag": "Default string"},
		{"Table Type": 17, "Device Locator": "A1"},
		{"Table Type": 17, "Device Size": 17179869184, "Configured Speed (MT/s)": 4800, "Speed (MT/s)": 5600, "Serial Number": "00000000"},
		{"Table Type": "17", "Device Size": "16.00 GB", "Part Number": "ABC", "Serial Number": "02"}
	]});
	assert.equal(r.count, 3);
	assert.equal(r.fields.serial, "DEMO-PC");
	assert.equal(r.fields.kind, "笔记本电脑");
	assert.equal(r.fields.asset, "");
	assert.equal(r.rows[0][1], "主板型号");
	assert.equal(r.rows[0][3], "DEMO-BOARD");
	assert.equal(r.rows[2][2], "16 GB · 4800 MT/s");
	assert.equal(r.rows[2][3], "");
	assert.equal(r.rows[3][2], "16 GB");
	assert.equal(r.rows[3][3], "02");
});

test("混合架构不重复计件，双路同型号 CPU 保留两个实体插槽", () => {
	const CPUID = {
		"CPU0-P": {Brand: "测试 CPU", Cores: 6, "Logical CPUs": 12},
		"CPU1-E": {Brand: "测试 CPU", Cores: 4, "Logical CPUs": 4}
	};
	const cpu = {"Table Type": 4, "Processor Version": "测试 CPU", "Core Count": 10, "Thread Count": 16};
	assert.equal(inventory({CPUID}).rows[1][2], "10 核 16 线程");
	const dual = inventory({CPUID, SMBIOS: [cpu, {...cpu}, {...cpu, Status: "Unpopulated Disabled"}]});
	assert.equal(dual.count, 2);
	assert.equal(dual.rows[2][0], "处理器 2");
	assert.equal(dual.rows[2][2], "10 核 16 线程");
});

test("每块物理盘与健康明细一一对应，保留 0 小时，缺失健康值不推断正常", () => {
	const r = inventory({Disks: [
		{Type: "File", "HW Name": "虚拟盘"},
		{Path: "\\\\.\\CdRom0", "HW Name": "光驱"},
		{"HW Name": "硬盘甲", "Power On Time (Hours)": 0, "Health Status": "Caution (8%)", SSD: true},
		{"HW Name": "硬盘乙", "Power On Time (Hours)": "-", "Serial Number (Raw)": "1234"}
	]});
	assert.equal(r.health.length, 2);
	assert.equal(r.health[0].label, r.rows[3][0]);
	assert.equal(r.health[0].status, "警告 (8%)");
	assert.equal(r.health[0].usage[0], "0 小时");
	assert.equal(r.health[1].label, r.rows[4][0]);
	assert.equal(r.health[1].status, "");
	assert.equal(r.health[1].usage[0], "");
	assert.equal(r.rows[4][3], "1234");
});

const diskReport = (fields, smart = true) =>
	inventory({SmartRequested:smart, Disks:[{"HW Name":"模拟设备", SSD:true, ...fields}]}).health[0];

test("寿命评级在各边界正确，未返回详情时区分跳过和待核实", () => {
	for (const [life, grade] of [[100,"良好"],[90,"良好"],[89,"正常"],[70,"正常"],[69,"关注"],[50,"关注"],
		[49,"较高"],[30,"较高"],[29,"高"],[10,"高"],[9,"极高"],[0,"极高"]]) {
		const disk = diskReport({"Health Status":"Good (" + life + "%)"});
		assert.equal(disk.grade, grade);
		assert.equal(disk.status, "正常 (" + life + "%)");
	}
	assert.equal(diskReport({},false), undefined);
	for (const state of ["","Unknown","Good","Good (101%)","Good (-1%)","Unknown (98%)"]) {
		assert.equal(diskReport({"Health Status":state}).grade, "待核实");
	}
	assert.equal(diskReport({"Health Status":"Good", SSD:false}).grade, "正常");
	assert.equal(diskReport({"Health Status":"Caution (8%)"}).grade,"极高");
	assert.equal(diskReport({"Health Status":"Bad (98%)"}).grade,"极高");
});

test("NVMe 使用介质计数而非日志条数，备用下限和关键告警优先于寿命", () => {
	const nv = {"Health Status":"Good (99%)","Critical Warning":0,"Available Spare":100,
		"Available Spare Threshold":10,"Media and Data Integrity Errors":"0"};
	const row = diskReport(nv);
	assert.deepEqual([row.grade,row.errors,row.reserve],["良好","0 次","100%\n阈值 10%"]);
	for (const [change, grade, reason] of [
		[{"Available Spare":9},"极高","备用不足"],[{"Available Spare":10},"高","备用达阈值"],
		[{"Critical Warning":8},"极高","只读保护"],[{"Critical Warning":4},"极高","可靠性下降"],
		[{"Critical Warning":1},"极高","备用不足"],[{"Critical Warning":2,"Health Status":"Bad (99%)"},"高","温度告警"],
		[{"Media and Data Integrity Errors":"1"},"高","不可校正错误"],[{"Temperature (C)":72},"关注","温度偏高"]
	]) {
		const r = diskReport({...nv,...change});
		assert.equal(r.grade, grade);
		assert.ok(r.reason.includes(reason));
		assert.match(r.advice, /备份|散热/);
	}
	for (const spare of [null,0,101,255,-1,""]) {
		assert.equal(diskReport({...nv,"Available Spare":spare,"Available Spare Threshold":0}).reserve,"");
	}
	for (const invalid of [null,-1,"-1","",false,1.5,Number.MAX_SAFE_INTEGER+1,String(1n<<128n)]) {
		assert.equal(diskReport({...nv,"Media and Data Integrity Errors":invalid}).errors,"");
	}
});

test("离线导入按 SMART 格式和名称解析，支持旧版十六进制和 128 位计数", () => {
	const nv = {"Health Status":"Good (93%)","SMART Format":"RawValues(7)",
		"SMART 01":"00000000000000 Critical Warning","SMART 03":"00000000000064 Available Spare",
		"SMART 04":"0000000000000A Available Spare Threshold","SMART 0E":"00000000000000 Media and Data Integrity Errors",
		"SMART 0F":"00000000000ABC Number of Error Information Log Entries"};
	const ok = diskReport(nv,false);
	assert.equal(ok.grade,"良好");
	assert.equal(ok.errors,"0 次");
	assert.equal(ok.reserve,"100%\n阈值 10%");
	assert.equal(diskReport({...nv,"SMART 0E":"00000000000011 Vendor Specific"}).errors,"");
	assert.equal(diskReport({...nv,"SMART 0E":"00000000000000010000000000000000 Media and Data Integrity Errors"}).errors,"18446744073709551616 次");
	assert.match(read("libcdi/libcdi.cpp"),/data->Id == 0x0E[\s\S]+log\[160 \+ i\]/);
});

test("SATA 单位独立，忽略 CRC、厂商私有坏块、错误日志及同号属性", () => {
	const disk = {"SMART Format":"Cur Wor Thr RawValues(6)", "Health Status":"Good", SSD:false,
		"SMART 01":"100 100 010 0000000000FF Read Error Rate", "SMART 03":"100 100 020 0000000000FF Spin-Up Time",
		"SMART C7":"100 100 --- 0000000000AB UltraDMA CRC Error Count","SMART AA":"100 100 010 000000000007 Bad Block Count",
		"SMART C6":"100 100 001 000000000000 Uncorrectable Sector Count"};
	const ok = diskReport(disk,false);
	assert.equal(ok.errors,"不可校正 0 扇区");
	assert.equal(ok.reserve,"");
	assert.equal(ok.grade,"正常");
	const errors = diskReport({...disk,"SMART BB":"100 100 --- 00000000000A Reported Uncorrectable Errors",
		"SMART C6":"100 100 --- 000000000002 Uncorrectable Sector Count","SMART C5":"100 100 --- 000000000003 Current Pending Sector Count",
		"SMART 05":"100 100 001 000000000004 Reallocated Sectors Count"});
	assert.equal(errors.errors,"报告 10 次\n不可校正 2 扇区");
	assert.equal(errors.grade,"高");
	assert.match(errors.reason,/待处理扇区 3、重映射扇区 4/);
	assert.equal(diskReport({...disk,SSD:true,"SMART A1":"100 100 000 000000000014 Number of Valid Spare Blocks"}).reserve,"20 块");
});

test("过滤 NPU 和显示适配器的重复条目，无 GPU 明细时用 PCI 显示控制器补充", () => {
	const PCI = [{"Class Code": "030000", Description: "独显"}, {"Class Code": "060000", Description: "其他设备"}];
	const r = inventory({
		GPU: [{Device: "核显", "Integrated GPU": true}, {Device: "独显", "Total Memory": "8.00 GB"}, {NPU: true, Device: "NPU"}],
		PCI, Display: [{ID: "DEMO-DISPLAY", "Display Name": "屏幕"}, {Device: "DISPLAY1", Name: "独显"}]
	});
	assert.equal(r.count, 3);
	assert.equal(r.rows[5][2], "显存 8 GB");
	assert.equal(r.rows[6][1], "屏幕");
	assert.equal(inventory({PCI}).rows[4][1], "独显");
});

test("机箱便签合并同规格内存，优先配置速率，混合规格分别列出", () => {
	const dimm = {"Table Type":17, "Device Size":17179869184, "Device Type":"DDR5",
		"Configured Speed (MT/s)":5600, "Speed (MT/s)":6000};
	const modules = [dimm, {...dimm, "Device Size":"16.00 GB"}, {"Table Type":17}];
	assert.equal(inventory({SMBIOS:modules}).sticker.Memory, "32 GB DDR5 5600 MT/s （16 GB × 2）");
	modules.push({...dimm, "Device Size":"8 GB", "Configured Speed (MT/s)":"0", "Speed (MT/s)":4800},
		{...dimm, "Configured Speed (MT/s)":null});
	assert.equal(inventory({SMBIOS:modules}).sticker.Memory,
		"共 56 GB\n16 GB DDR5 5600 MT/s × 2\n8 GB DDR5 4800 MT/s\n16 GB DDR5 6000 MT/s");
	assert.equal(inventory({SMBIOS:[{"Table Type":17, "Device Size":"8 GB"}]}).sticker.Memory, "8 GB");
});

// 使用虚构的设备型号和规格组合，保留厂商名称以验证品牌识别。
test("便签显示内存品牌，合并同品牌同规格模块，缺失品牌不误用厂商代码", () => {
	const dimm = {"Table Type":17,"Device Size":"16 GB","Device Type":"DDR4","Configured Speed (MT/s)":3200};
	const label = (...modules) => inventory({SMBIOS:modules}).sticker.Memory;
	const kingston = {...dimm,Manufacturer:"Kingston"};
	const fallback = {...dimm,Manufacturer:"0198","Module Manufacturer":"KINGSTON"};
	assert.equal(label(kingston),"Kingston 16 GB DDR4 3200 MT/s");
	assert.equal(label(kingston,fallback),"Kingston 32 GB DDR4 3200 MT/s （16 GB × 2）");
	assert.equal(label(kingston,{...dimm,Manufacturer:"Samsung"}),
		"共 32 GB\nKingston 16 GB DDR4 3200 MT/s\nSamsung 16 GB DDR4 3200 MT/s");
	assert.equal(label({...dimm,Manufacturer:"0x0000"}),"16 GB DDR4 3200 MT/s");
});

test("便签简写厂商并去掉 CPU 商标，清单保留原始厂商和处理器名称", () => {
	const manufacturer = "Micro-Star International Co., Ltd.";
	const cpu = "Intel(R) Core(TM) DEMO-X1 CPU @ 3.20GHz";
	const result = inventory({
		Mainboard:{Manufacturer:manufacturer, "Board Name":"DEMO-BOARD (MS-DEMO)",
			"System Manufacturer":manufacturer, "System Product":"MS-DEMO"},
		SMBIOS:[{"Table Type":4,"Processor Version":cpu}]
	});
	assert.equal(result.sticker.Board,"MSI DEMO-BOARD (MS-DEMO)");
	assert.equal(result.sticker.Cpu,"Intel Core DEMO-X1 @ 3.20GHz");
	assert.equal(result.fields.model,manufacturer + " MS-DEMO");
	assert.equal(result.rows[0][1],manufacturer + " DEMO-BOARD (MS-DEMO)");
	assert.equal(result.rows[1][1],cpu);
	const other = inventory({Mainboard:{Manufacturer:"ASUSTeK COMPUTER INC.", "Board Name":"ASUS DEMO-B"},
		CPUID:{CPU0:{Brand:"AMD® Ryzen™ DEMO-Y2"}}});
	assert.equal(other.sticker.Board,"ASUS DEMO-B");
	assert.equal(other.sticker.Cpu,"AMD Ryzen DEMO-Y2");
});

test("便签只去掉型号末尾或主频前的 CPU，保留型号中间的 CPU", () => {
	const label = Brand => inventory({CPUID:{CPU0:{Brand}}}).sticker.Cpu;
	assert.equal(label("Intel Core DEMO-X1 CPU"), "Intel Core DEMO-X1");
	assert.equal(label("Intel Core DEMO-X1 CPU@3.20GHz"), "Intel Core DEMO-X1 @3.20GHz");
	assert.equal(label("Intel Xeon CPU DEMO-Z v4"), "Intel Xeon CPU DEMO-Z v4");
});

test("便签按标称容量合并原始字节与离线数据，完整清单仍按 1024 换算", () => {
	const hdd = {"HW Name":"WDC DEMO-HDD",Size:2000000000000,SSD:false};
	const ssd = {"HW Name":"Lexar DEMO-SSD",Size:"500000000000",SSD:true};
	const result = inventory({Disks:[hdd,ssd,{...hdd,Size:"1.82 TB"},{...ssd,Size:"465.66 GB"}]});
	assert.equal(result.sticker.Disk,"Western Digital 2 TB HDD × 2\nLexar 500 GB SSD × 2");
	assert.equal(result.rows[3][2],"1.82 TB · HDD");
	assert.equal(result.rows[4][2],"465.66 GB · SSD");
	const capacities = [480100000000,512100000000,1000100000000,1920100000000,4000100000000,"3.63 TB"];
	assert.equal(inventory({Disks:capacities.map(Size=>({Size}))}).sticker.Disk,
		"480 GB\n512 GB\n1 TB\n1.92 TB\n4 TB × 2");
});

test("便签硬盘按品牌、容量、介质分组，通用厂商名不当品牌，未知型号原样保留", () => {
	const disk = {"Vendor ID":"ATA", "HW Name":"Samsung DEMO-A", Size:"512 GB", SSD:true};
	const result = inventory({Disks:[
		disk, {...disk, "Vendor ID":"NVMe", "HW Name":"NVMe SAMSUNG DEMO-B"},
		{...disk, Size:"1 TB"}, {...disk, SSD:false},
		{"Vendor ID":"WDC", "Product ID":"WD-DEMO", Size:"1 TB", SSD:false},
		{"Vendor ID":"NVMe", "Product ID":"ZX-123", Size:"2 TB"},
		{"HW Name":"NVMe", "Product ID":"Kingston DEMO-C", Size:"1 TB", SSD:true},
		{...disk, Type:"Virtual"}, {...disk, Path:"CdRom0"}
	]});
	assert.equal(result.sticker.Disk, "Samsung 512 GB SSD × 2\nSamsung 1 TB SSD\nSamsung 512 GB HDD\nWestern Digital 1 TB HDD\nZX-123 2 TB\nKingston 1 TB SSD");
});

test("便签仅取核心硬件，双显卡和 PCI 回退不引入序列号或地址", () => {
	const pci = [{"Class Code":"030000", Description:"测试显卡", BDF:"PRIVATE"}];
	const result = inventory({
		SMBIOS:[{"Table Type":4,"Processor Version":"CPU A","Serial Number":"PRIVATE"}],
		Mainboard:{"Board Name":"DEMO-B", "Serial Number":"PRIVATE"},
		GPU:[{Device:"核显"},{Device:"独显","Total Memory":"8 GB","Serial Number":"PRIVATE"},{NPU:true,Device:"PRIVATE"}],
		PCI:pci, Display:[{ID:"PRIVATE"}], Disks:[{"Serial Number":"PRIVATE","Health Status":"Bad"}],
		Network:[{Type:"Ethernet",Description:"PRIVATE"}]
	});
	assert.deepEqual({...result.sticker}, {Cpu:"CPU A", Board:"DEMO-B", Memory:"", Disk:"", Gpu:"核显\n独显 8 GB"});
	assert.equal(inventory({PCI:pci}).sticker.Gpu,"测试显卡");
});

test("不接受空报告或其他 JSON", () => {
	for (const data of [null, [], {}, {GPU: []}, {SMBIOS: [{"Table Type": 17}]}])
		assert.throws(() => inventory(data), /没有可识别/);
});

test("只按网卡列出 IPv4，优先永久地址，断开的无线网卡保留 DNS", () => {
	// 网卡样例仅使用文档保留网段和本地管理的模拟 MAC 地址。
	const card = {Type:"Ethernet", Description:"LAN", Status:"Active", "MAC Address":"02:00:00:00:00:02"};
	const n = inventory({Network:[
		{...card, "Permanent Address":"020000000001", Unicasts:[{IPv4:"192.0.2.3"},"192.0.2.4","127.0.0.1","192.0.2.3","::1"],
			Gateways:[{IPv4:"192.0.2.1"},"0.0.0.0"], "DNS Servers":["192.0.2.2","203.0.113.1","::1","300.0.0.1"]},
		{...card, Type:"IEEE 802.11 Wireless", Status:"Deactive", "DNS Servers":["198.51.100.1"], "WLAN Profile":"要排除"},
		...["Bluetooth Network","Hyper-V Virtual Ethernet","VMware","VPN","TAP-Windows","蓝牙网络"].map(Description=>({...card,Description})),
		{...card,HardwareInterface:false},{...card,Virtual:true},{...card,Type:"Tunnel"}
	]});
	assert.equal(n.network.length,2);
	assert.equal(n.network[0][0],"有线 · LAN\n02-00-00-00-00-01");
	assert.deepEqual(Array.from(n.network[0].slice(1)),["已连接","192.0.2.3\n192.0.2.4","192.0.2.1","192.0.2.2\n203.0.113.1"]);
	assert.match(n.network[1][0], /02-00-00-00-00-02（当前）/);
	assert.deepEqual(Array.from(n.network[1].slice(1)), ["未连接","","","198.51.100.1"]);
	assert.doesNotMatch(JSON.stringify(n),/要排除/);
});
test("按电池分别估算，忽略无效值，缺失循环与零次不同", () => {
	const a = {"Designed Capacity":"60000 mWh","Full Charged Capacity":"51000 mWh","Charge cycles":326};
	const r = inventory({Battery:{BAT10:{...a,"Full Charged Capacity":"60001 mWh"}, BAT0:a,
		BAT1:{"Designed Capacity":"100","Full Charged Capacity":"79","Charge cycles":0},
		BAT2:{"Designed Capacity":"0 mWh","Full Charged Capacity":"100 mWh"},
		BAT3:{...a,"Full Charged Capacity":"4294967295 mWh"},
		BAT4:{...a,"Full Charged Capacity":"50"}}});
	assert.equal(r.batteries.length,6);
	assert.deepEqual(Array.from(r.batteries[0].slice(1)),["60,000 mWh","51,000 mWh","85.0%","15.0%","326 次"]);
	assert.equal(r.batteries[1][3],"79.0%");
	assert.match(r.batteries[1][1],/相对值/);
	assert.match(r.batteries[1][5],/可能不支持/);
	for(const i of [2,3,4]) assert.equal(r.batteries[i][3],"");
	assert.equal(r.batteries[2][5],"");
	assert.equal(r.batteries[5][4],"0.0%");
});
test("无电池、状态未知和默认不采集 SMART", () => {
	const data={Disks:[{"HW Name":"SSD"}]};
	assert.equal(inventory(data).health.length,0);
	assert.equal(inventory({...data,Battery:{"Battery Status":"NO BATTERY"}}).batteries.length,0);
	assert.match(inventory({...data,BatteryUnknown:true}).warnings,/已跳过/);
});

test("专用版从解决方案生成，不在通用版混装启动器或重新分发硬件驱动", () => {
	const build = read("build-asset.ps1");
	assert.match(build, /MSBuild nwinfo\.sln .*NWinfoAssetOnly=true/);
	assert.match(build, /libcdi:Rebuild;nwinfo:Rebuild/);
	assert.match(build, /SHA256SUMS\.txt/);
	assert.doesNotMatch(build, /\.sys\b|\.bin\b|copy_res\.ps1|downloadfile/i);
	assert.doesNotMatch(read("copy_res.ps1"), /asset-report\.cmd/);
	assert.match(read("asset-report.ps1"), /Test-InventoryPackage\s+Add-Type/);
});

test("桌面预览关闭自动填充和外跳，无界面打印仅用一次性回环地址", () => {
	const preview = read("asset-preview.ps1");
	assert.match(preview, /IsInPrivateModeEnabled = \$true/);
	assert.match(preview, /IsGeneralAutofillEnabled = \$false/);
	assert.match(preview, /IsPasswordAutosaveEnabled = \$false/);
	assert.match(preview, /add_NavigationStarting/);
	assert.match(preview, /data:text\/html;charset=utf-8;base64,/);
	assert.match(preview, /\$e\.Uri -cne \$state\.templateUri/);
	assert.match(preview, /\$state\.started = \$true/);
	assert.match(preview, /\$e\.Source -ne 'about:blank'/);
	assert.doesNotMatch(preview, /\$e\.Uri\.(?:StartsWith|Contains)\(['"]data:/);
	assert.match(preview, /add_NewWindowRequested/);
	assert.match(preview, /PostWebMessageAsJson/);
	assert.match(preview, /\[Net\.IPAddress\]::Loopback, 0/);
	assert.match(preview, /Cache-Control: no-store/);
	assert.doesNotMatch(preview, /WriteAllText|WriteAllBytes|Out-File|Set-Content/);
});

test("独立页面无需导入即可查看说明，说明不参与打印", () => {
	const js = template.match(/<script>\s*("use strict";[\s\S]*?)<\/script>/)[1];
	const nodes = {};
	const node = id => nodes[id] ??= {};
	const document = {getElementById:node, querySelectorAll:()=>[]};
	const guide = node("guide");
	guide.showModal = () => { guide.open = true; };
	guide.close = () => { guide.open = false; };
	vm.runInNewContext(js, {document, window:{addEventListener(){}}});
	node("help").onclick();
	assert.equal(guide.open,true);
	node("closeGuide").onclick();
	assert.equal(guide.open,false);
	assert.match(template, /@media print\s*\{[^@]*#guide, #guide::backdrop[^{]*\{ display: none !important;/);
});

test("手动保存才发送修改的字段，自动回填和导入隔离", () => {
	const js = template.match(/<script>\s*("use strict";[\s\S]*?)<\/script>/)[1];
	const nodes = {};
	let receive, edit;
	const node = id => nodes[id] ??= {
		id, value:"", style:{}, nextElementSibling:{}, after(){}, closest(){return this;}, classList:{add(){},toggle(){}},
		addEventListener(type, fn){ if(type === "input") edit = fn; }
	};
	const fields = ["asset","department","model","notes","date"].map(node);
	const document = {
		getElementById:node, querySelector:node, createElement:()=>({setAttribute(){}}),
		querySelectorAll:selector => selector.includes("textarea") ? fields : []
	};
	const sent = [];
	const webview = {addEventListener:(t,fn)=>{receive=fn;},postMessage:m=>sent.push(m)};
	const ctx = vm.createContext({document,window:{chrome:{webview},addEventListener(){},confirm:()=>false}});
	vm.runInContext(logic,ctx);
	vm.runInContext(js,ctx);
	vm.runInContext("renderRows = renderHealth = () => {};",ctx);
	const data = {Mainboard:{"System Product":"新型号"},Disks:[{"HW Name":"测试盘"}],
		Registration:{asset:"IT-12",department:"办公室",notes:"旧备注"}};
	receive({data});
	assert.equal(sent.at(-1),"rendered",node("status").textContent);
	assert.equal(node("asset").value,"IT-12");
	assert.equal(node("model").value,"新型号");
	node("notes").value = "";
	node("model").value = "人工校正";
	edit();
	assert.deepEqual(sent,["ready","rendered","registrationDirty"]);
	assert.equal(node("saveRegistration").disabled,false);
	node("saveRegistration").onclick();
	assert.ok(sent.at(-1).startsWith("saveRegistration:"));
	assert.deepEqual(JSON.parse(sent.at(-1).slice("saveRegistration:".length)),
		{asset:"IT-12",department:"办公室",model:"人工校正"});
	assert.equal(node("load").disabled,true);
	receive({data:{type:"registrationResult",error:false}});
	assert.match(node("registrationStatus").textContent,/登记已保存/);
	assert.equal(node("load").disabled,false);
	assert.equal(node("saveRegistration").disabled,true);
	node("asset").value = "IT-13";
	edit();
	node("saveRegistration").onclick();
	receive({data:{type:"registrationResult",error:true}});
	assert.match(node("registrationStatus").textContent,/未保存/);
	assert.equal(node("saveRegistration").disabled,false);
	vm.runInContext('loadReport({Disks:[{"HW Name":"其他盘"}]},"导入")',ctx);
	assert.equal(node("asset").value,"IT-13");
	ctx.window.confirm = () => true;
	const count = sent.length;
	vm.runInContext('loadReport({Disks:[{"HW Name":"其他盘"}],Registration:{asset:"不可信"}},"导入")',ctx);
	assert.equal(node("asset").value,"");
	node("department").value = "另一台";
	edit();
	assert.equal(node("saveRegistration").hidden,true);
	assert.deepEqual(sent.slice(count),["registrationClean","registrationDirty"]);
});

test("桌面 PDF 保存只发送操作名称，提交前同步补录，取消后可再次保存", () => {
	const js = template.match(/<script>\s*("use strict";[\s\S]*?)<\/script>/)[1];
	const nodes = {};
	const node = id => nodes[id] ??= {value:"", hidden:true, disabled:true, style:{}, classList:{add(){},toggle(){}}, addEventListener(){}};
	const field = {value:"部门 A", nextElementSibling:{},after(){}};
	const sends = [];
	let receive;
	const document = {
		title:"电脑硬件资产清单 · NWinfo 1.0.12-20000101",
		getElementById:node, querySelector:node,
		querySelectorAll:selector => selector.includes("textarea") ? [field] : [],
		createElement:() => ({setAttribute(){}})
	};
	const webview = {addEventListener:(type,fn)=>{receive=fn;},postMessage:value=>sends.push(value)};
	const ctx = vm.createContext({document,window:{chrome:{webview},addEventListener(){}}});
	vm.runInContext(logic,ctx);
	vm.runInContext(js,ctx);
	assert.equal(node("savePdf").hidden,false);
	assert.equal(node("saveUsb").disabled,true);
	// 只测试页面与宿主之间的保存协议，表格映射另有测试。
	vm.runInContext('loadReport = () => { byId("report").hidden=false; setBusy(false); }',ctx);
	receive({data:{}});
	node("savePdf").onclick();
	node("saveUsb").onclick();
	assert.equal(field.nextElementSibling.textContent,"部门 A");
	assert.equal(node("report").inert,true);
	assert.equal(node("help").disabled,true);
	assert.deepEqual(sends,["ready","rendered","savePdf"]);
	receive({data:{type:"saveResult",message:"已取消保存"}});
	assert.equal(node("status").textContent,"已取消保存");
	assert.equal(node("saveUsb").disabled,false);
	field.value="部门 B";
	node("saveUsb").onclick();
	assert.equal(sends.at(-1),"saveUsb");
	assert.equal(field.nextElementSibling.textContent,"部门 B");
	receive({data:{type:"saveResult",message:"PDF 已保存到 U 盘"}});
	assert.equal(node("status").textContent,"PDF 已保存到 U 盘");
	assert.equal(node("report").inert,false);
	assert.equal(node("help").disabled,false);
	assert.equal(field.value,"部门 B");
	node("asset").value = "DEMO-001";
	node("model").value = "模拟整机";
	node("format").value = "sticker";
	node("format").onchange();
	assert.equal(node("printLabel").textContent,"打印便签");
	assert.equal(document.title,"机箱便签 - DEMO-001 · NWinfo 1.0.12-20000101");
	assert.equal(node("stickerAsset").textContent,"DEMO-001");
	assert.equal(node("stickerModel").textContent,"模拟整机");
	node("model").value = "Micro-Star International Co., Ltd. MS-DEMO";
	node("model").oninput();
	assert.equal(node("stickerModel").textContent,"MSI MS-DEMO");
	assert.equal(node("model").value,"Micro-Star International Co., Ltd. MS-DEMO");
	node("model").value = "模拟整机";
	node("asset").value = " ";
	node("asset").oninput();
	assert.equal(node("stickerAsset").textContent,"");
	for (const id of ["savePdf","saveUsb"]) {
		node(id).onclick();
		assert.equal(sends.at(-1),id + "Sticker");
		assert.equal(node("format").disabled,true);
		receive({data:{type:"saveResult",message:"已保存"}});
		assert.equal(node("format").disabled,false);
	}
	node("format").value = "report";
	node("format").onchange();
	assert.equal(node("printLabel").textContent,"打印清单");
	assert.equal(document.title,"电脑硬件资产清单 · NWinfo 1.0.12-20000101");
	assert.equal(field.value,"部门 B");
	assert.equal(node("model").value,"模拟整机");
});
