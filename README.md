# Ez易压

**Ez易压** 是一款为 macOS 原生开发的解压缩工具：在 Finder 里右键就能用，也可以先预览压缩包、只解压需要的部分。无 Electron、无第三方运行时，使用 Swift + AppKit 编写，内置 7-Zip 引擎。

**当前版本：1.9.0** · [下载最新版](../../releases/latest) · [更新日志](CHANGELOG.md)

## 亮点

- **Finder 右键二级菜单**：不打开主程序，直接预览、解压到桌面/文稿/下载、测试压缩包，或压缩为 ZIP / 7Z / TAR.GZ。
- **预览与选择性解压**：目录树浏览，按需勾选文件/文件夹解压，支持搜索、列排序和 Quick Look 预览。
- **嵌套压缩包**：压缩包里的压缩包可双击进入，支持多层嵌套，带路径导航与返回。
- **复制与拖拽导出**：预览列表里 `⌘C` 复制真实文件，或直接拖到 Finder / 桌面。
- **标签页与独立窗口**：打开新压缩包时新建标签页（默认）或独立窗口，适合并排对比。
- **双击压缩包预览**：可把 ZIP、7Z、RAR、TAR 等格式的默认打开方式设为 Ez易压。
- **Windows 兼容**：自动排除 macOS 元数据；检测 Windows 非法文件名；可选 GBK 文件名 ZIP，兼容旧版 Windows 自带解压。
- **通知设置**：成功后可选择不提示 / 应用内提示 / 系统通知；失败始终弹窗。

## 截图

![Ez易压预览窗口](Docs/ez-preview.png)

![Ez易压标签页](Docs/ez-tabs.png)

![Ez易压设置](Docs/ez-settings.png)

![Ez易压欢迎页](Docs/ez-welcome.png)

> 每个版本的更新内容见 [CHANGELOG.md](CHANGELOG.md)。

---

## 功能

### Finder 右键菜单（BetterZip 风格）

选中文件或压缩包后右键，会直接出现 Ez易压的菜单项，而不是藏在“服务”二级菜单里：

```text
预览压缩包内容…
解压到 ▸
    桌面
    文稿
    下载
    与压缩包相同位置
    选择位置…
快速操作 ▸
    解压到桌面，压缩包移至废纸篓
    解压到下载，压缩包移至废纸篓
    测试压缩包
压缩为 ▸
    ZIP · 保存到当前文件夹 / 桌面
    7Z  · 保存到当前文件夹 / 桌面
    TAR.GZ · 保存到当前文件夹
    7Z 加密 · 保存到当前文件夹…
    选择格式与位置…
```

- 只解压压缩包时，不需要先打开 Ez易压；会显示一个紧凑的任务窗口和进度。
- 支持多选压缩包后分别解压到同一个位置。
- “移至废纸篓”只会在解压成功后执行，并且使用系统废纸篓，可恢复。
- 普通文件/文件夹支持直接压缩为 ZIP 或 7Z；7Z 加密会弹出密码输入框。
- 右键解压加密压缩包时会先弹出密码输入框，验证通过后才开始写入目标文件夹。
- Finder 工具栏会加载一个 Ez易压按钮；即使右键菜单暂时没有刷新，也可以从工具栏打开“新建压缩包…”或主程序。
- 设置页提供“修复 Finder 集成”按钮，可重新注册扩展并重启 Finder。

### 预览与选择性解压

- 以目录树显示压缩包内容：名称、解压后大小、压缩后大小、修改时间、压缩方式。
- 支持展开/折叠、按列排序、搜索过滤。
- 可以只选中一个文件夹或几个文件，然后点击“解压”，只解压这些内容。
- 双击文件或按空格，可将单个文件临时解出来并用 Quick Look 预览；关闭预览窗口后自动清理临时文件。
- 压缩包内的条目如果本身也是 Ez易压能识别的压缩包，双击即可进入它的内容；顶部的路径导航和“返回”按钮可以逐层返回，并尽量恢复原来的展开、选中和滚动位置。
- 右键“复制文件”或按 `⌘C`，可以把真实文件或文件夹放到剪贴板，再直接粘贴到 Finder；“复制压缩包内路径”仍然只复制文本路径。
- 选中文件或文件夹后可直接拖到 Finder 窗口、桌面或其他接受文件投放的位置，松手后复制到鼠标所在位置。拖拽采用按需解压，取消拖拽不会生成文件；只能向外复制，不会改写压缩包。
- 加密压缩包会提示输入密码；密码只在当前会话/操作中使用，不写入磁盘。
- 解压结果会保留压缩包内唯一的顶层文件夹，不会出现 `设计资料/设计资料/…` 这种重复目录。
- 支持把压缩包直接拖入窗口。

### 多窗口与标签页

- **设置 → 通用 → 打开新压缩包时** 可以选择：
  - **新建标签页（默认）**：已打开一个压缩包后，再打开另一个路径的压缩包会在当前窗口新增 macOS 原生标签页。
  - **新建独立窗口**：每个压缩包使用一个完整独立窗口，适合左右并排对比。
- 标签页各自保留侧边栏、工具栏、搜索、选中状态和嵌套压缩包返回状态。
- 同一个路径已经打开时，会直接切到已有的标签页或窗口，不重复打开。
- 当前窗口还在欢迎页或资源库、尚未打开压缩包时，会直接在当前窗口加载第一个压缩包。
- 工具栏“打开”、拖入压缩包和 Finder 双击打开都遵循同一套规则。

![Ez易压标签页](Docs/ez-tabs.png)

### 双击打开压缩包（可选）

macOS 默认双击 ZIP 等压缩包会调用系统“归档实用工具”直接解压。可以在 **设置 → Finder → 双击压缩包** 中选择：

- **使用系统默认（直接解压）**：保持 macOS 的默认行为；关闭本设置时会恢复启用前的默认打开方式。
- **在 Ez易压中打开预览**：把 ZIP、7Z、RAR、TAR、GZ、BZ2、XZ 等压缩包的默认打开方式设为 Ez易压。之后在 Finder 中双击压缩包会直接打开预览窗口，而不是立刻解压。

说明：

- 只修改“双击时用哪个应用打开”，不会修改压缩包内容，也不会自动解压。
- DMG、ISO、EPUB、JAR 等系统已有专用打开方式的格式不受影响。
- 设置页会显示当前 ZIP 的默认打开方式；如果被其他应用或系统设置改掉，重新选择一次即可恢复。

![双击压缩包设置](Docs/ez-double-click.png)

### 创建压缩包

- 支持 ZIP、7Z、TAR、TAR.GZ、TAR.BZ2、TAR.XZ。
- ZIP / 7Z 有 5 档压缩级别；TAR 系列使用系统 tar 工具，不提供密码和级别选项。
- 7Z 支持 AES-256 密码加密并隐藏文件名。
- 可选择保存位置和压缩包名称；重名时自动生成“名称 2”。
- **默认排除 macOS 元数据**：`.DS_Store`、`__MACOSX`、`._*`、`.Spotlight-V100`、`.Trashes`、`.fseventsd` 等不会进入新压缩包，TAR 系列同样适用。
- 完成提示可分别设置为“不提示 / 应用内提示 / 系统通知”；失败始终弹窗。
- 该清理只针对压缩包内容，不是让 Ez易压本身跨平台运行；压缩包拿到 Windows、Linux、NAS 等设备上会更干净。

### 设置

点击工具栏右侧的齿轮，或按 `⌘,` 打开设置：

- **通用**：默认压缩格式（ZIP / 7Z / TAR / TAR.GZ / TAR.BZ2 / TAR.XZ）、默认压缩级别、默认解压位置、任务完成后自动在 Finder 中显示、打开新压缩包时新建标签页还是独立窗口。
- **元数据**：自动排除 macOS 元数据（默认开启）；压缩、预览和解压时都会生效。
- **通知**：分别设置解压和压缩成功后的提示方式：
  - 不提示
  - 应用内提示（默认）
  - 系统通知
  - 失败时始终弹出错误窗口，不受成功提示设置影响
- **Windows**：默认旧版 Windows 自带解压兼容 ZIP、压缩前 Windows 非法文件名检测。
- **Finder**：选择双击压缩包时的行为（系统默认解压 / Ez易压打开预览）、查看 Finder 扩展状态、修复 Finder 集成、打开系统扩展设置。

![Ez易压设置](Docs/ez-settings.png)

![Ez易压通知设置](Docs/ez-notifications.png)

系统通知需要 macOS 通知权限；如果权限被拒绝，成功提示会自动回退为应用内提示，失败仍然始终弹窗。

### Windows 兼容

Ez易压提供两套 ZIP 文件名策略：

- **标准 ZIP（默认）**：文件名使用 UTF-8，并设置 ZIP UTF-8 标志；适合 Windows 7-Zip / WinRAR、macOS 和 Linux。
- **旧版 Windows 兼容 ZIP**：文件名使用 GBK（CP936）并清除 UTF-8 标志；适合中文 Windows 系统自带解压。

旧版模式可以：
- 在设置 → Windows 中设为默认；
- 或在“新建压缩包”窗口中逐次勾选；
- 仅适用于 ZIP，不支持密码。

同时默认开启 **Windows 非法文件名检测**，会检查：

- `? * : " < > |` 等 Windows 非法字符
- `CON`、`NUL`、`COM1` 等保留名称
- 结尾的空格或点
- 大小写不同的同名文件
- 符号链接和过长的路径

检测到问题时，压缩设置中会提示；旧版 Windows 兼容模式会自动把这些名称替换为 Windows 安全名称（只改变压缩包内名称，不修改原文件）。

> 说明：旧版 Windows 兼容 ZIP 是为中文 Windows 自带解压器准备的；在 macOS、Linux 或非中文 Windows 上，使用标准 UTF-8 ZIP 更合适。

![Windows 兼容设置](Docs/ez-windows.png)

![Windows 非法文件名检测](Docs/ez-windows-warning.png)

### 支持格式

由内置 7-Zip 26.05 引擎处理，包括：

解压支持：ZIP / ZIPX / 7Z / RAR / TAR / TAR.GZ / TAR.BZ2 / TAR.XZ / GZ / TGZ / BZ2 / TBZ / XZ / TXZ / ZST / TZST / LZMA / CAB / ISO / CPIO / DMG，以及 JAR / WAR / APK / XPI / EPUB 等 ZIP 容器格式。

创建支持：ZIP / 7Z / TAR / TAR.GZ / TAR.BZ2 / TAR.XZ。

| 格式 | 创建 | 解压 / 预览 |
|---|---|---|
| ZIP / ZIPX / 7Z | ✓ | ✓ |
| TAR / TAR.GZ / TAR.BZ2 / TAR.XZ | ✓ | ✓ |
| RAR（RAR4 / RAR5） | — | ✓ |
| GZ / BZ2 / XZ / ZST / LZMA / CAB / ISO / DMG 等 | — | ✓ |

![格式支持与 RAR 说明](Docs/ez-formats.png)

![TAR.GZ 预览](Docs/ez-targz.png)

RAR 只支持解压和浏览，不支持创建。RAR 的压缩算法是专有格式，Ez易压不捆绑 WinRAR/RARLAB 的专有 `rar` 工具；解压和预览使用 7-Zip 的 RAR 解码器。

演示压缩包 `Samples/加密资料.7z` 的密码是 `ez`。

---

## 安装

### 环境要求

- macOS 13 Ventura 或更高版本
- Apple Silicon（当前预编译包为 arm64；Intel 需要自行用源码重新构建）
- 已安装 Command Line Tools：`xcode-select --install`
- 不需要完整 Xcode
- Python 3 + Pillow 只在重新生成图标时需要（仓库已包含生成好的 `.icns`）

### 下载安装包

从 [Releases](../../releases/latest) 下载 `Ez易压-1.9.0.zip`，解压后把 `Ez易压.app` 拖入“应用程序”。

> 当前安装包为 ad-hoc 签名、未经 Apple 公证；首次打开若被 Gatekeeper 拦截，请右键 → 打开，或执行 `xattr -dr com.apple.quarantine /Applications/Ez易压.app`。

### 一条命令安装

```bash
cd Ez易压       # 仓库根目录
make install
```

`make install` 会：

1. 用 `scripts/build.sh` 编译应用和 Finder 扩展；
2. 安装到 `~/Applications/Ez易压.app`；
3. 向 macOS 注册 Finder 扩展，并重启 Finder 让扩展立即加载；
4. 启动 Ez易压。

> 从旧版 Ez 或 ArchiveX 升级：安装脚本会自动移除 `~/Applications/Ez.app` 或 `~/Applications/ArchiveX.app`。应用包标识保持 `com.archivex.app` 不变，因此原有设置、Finder 扩展授权和双击打开方式会继续生效。

也可以分步执行：

```bash
make build                 # 生成 build/Ez易压.app
./scripts/install.sh --no-build
```

### 启用 Finder 扩展

如果右键菜单没有出现：

1. 打开 **系统设置 → 通用 → 登录项与扩展 → Finder 扩展**（macOS 13 在“隐私与安全性 → 扩展”）。
2. 勾选 **Ez易压 Finder**。
3. 如果仍未出现，打开 Ez易压设置 → **Finder** → **修复 Finder 集成**。它会重新注册扩展，并提供重启 Finder 的操作。
4. 欢迎页的 Finder 提示现在只会在扩展未启用时出现；可以点“不再提示”隐藏，也可以在设置 → Finder 中重新开启。扩展启用后提示会自动消失。
5. 也可以手动执行：

![Finder 启用提示与“不再提示”](Docs/ez-finder-prompt.png)

```bash
killall Finder
```

Finder 会在重新启动后加载扩展。扩展的状态可以在 Ez易压欢迎页底部实时看到。

### 卸载

```bash
./scripts/uninstall.sh
```

会移除应用、Finder 扩展注册、命令缓存和预览缓存，不删除用户自己的压缩包。

---

## 使用

### Finder

- 双击压缩包：取决于设置；默认由系统直接解压，开启“在 Ez易压中打开预览”后会打开预览窗口。
- 右键单击一个压缩包：选择“预览压缩包内容…”打开预览窗口；或使用“解压到”直接解压。
- 右键单击普通文件/文件夹：使用“压缩为”生成压缩包。
- 右键单击桌面空白处：选择“新建压缩包…”打开主程序并选择要压缩的项目。
- 多选压缩包：右键“分别解压到”桌面、文稿、下载等位置。

### 预览窗口

- 工具栏 **打开**：选择任意压缩包。
- 工具栏 **新建**：选择文件/文件夹后打开压缩设置。
- 工具栏 **解压**：点击主按钮弹出菜单，可以解压所选、全部，或直接解压到桌面/下载/原目录。
- 工具栏 **预览**：对选中的单个文件使用 Quick Look。
- 工具栏 **测试**：检查压缩包完整性和密码。
- 搜索框：按名称或路径过滤目录树。
- 预览列表右键：可打开内层压缩包、解压所选、快速预览、复制真实文件、复制压缩包内路径。
- 预览列表拖拽：把选中的文件或文件夹拖到 Finder、桌面或其他接受文件的位置即可复制。
- 进入内层压缩包后，点击顶部“返回”回到上一层；内层需要不同密码时会再次提示。
- 打开另一个压缩包时：按设置新建标签页或独立窗口；同一路径已打开会直接切到已有标签页/窗口。
- 工具栏最右侧的齿轮打开设置；`⌘,` 也可以。
- 快捷键：`⌘O` 打开、`⌘C` 复制所选文件、`⇧⌘E` 解压所选、`⌘E` 全部解压、`⌘Y` 快速预览、空格快速预览、`⌘F` 搜索、`⌘T` 测试、`⌘R` 刷新。

### 权限提示

首次访问桌面、文稿或下载目录时，macOS 可能提示授予“文件与文件夹”访问权限。允许后 Ez易压才能读取这些位置的压缩包。若误点拒绝，可在 **系统设置 → 隐私与安全性 → 文件与文件夹** 中重新开启。

---

## 工程结构

```text
Ez易压/
├── Sources/
│   ├── Shared/                  # 应用与 Finder 扩展共用
│   │   ├── ArchiveTypes.swift   # 格式、条目、目标位置模型
│   │   ├── ArchiveCommand.swift # 命令 JSON、URL/粘贴板命令桥
│   │   └── Formatting.swift
│   ├── App/
│   │   ├── main.swift / AppDelegate.swift
│   │   ├── MainWindowController.swift
│   │   ├── ArchiveBrowserViewController.swift
│   │   ├── ArchiveEngine.swift  # 7-Zip 进程封装与输出解析
│   │   ├── ArchiveDefaultHandler.swift # 压缩包双击默认打开方式
│   │   ├── JobCenter.swift      # 解压/压缩任务与进度窗口
│   │   ├── CompressionOptionsWindowController.swift
│   │   ├── PreviewWindowController.swift
│   │   └── ...
│   └── Finder/
│       └── FinderSync.swift     # Finder Sync 扩展与二级菜单
├── Resources/                   # Info.plist、图标、扩展 entitlements
├── Vendor/7zz                   # 7-Zip 26.05 可执行文件
├── scripts/                     # 构建、安装、示例、图标、7-Zip 构建
├── Samples/                     # 演示压缩包
├── Docs/                        # 截图
└── Makefile
```

### 关键设计

- **Finder 扩展**使用 `FIFinderSync` 在右键菜单中直接插入顶层菜单项和二级子菜单；同时提供一个 Finder 工具栏项，让扩展在 Finder 启动时可靠加载。
- 菜单动作使用一组固定的 Objective-C selector，而不是依赖 `representedObject`。Finder 会把右键菜单复制到自己的进程；自定义对象可能丢失，而 selector 不会。
- 扩展在沙盒内通过 `getpwuid` 解析真实用户主目录，确保监控 `/Users/<用户名>/Desktop` 等目录，而不是扩展容器。
- 扩展是**沙盒化**的（Finder Sync 的注册/运行要求，`Resources/EzFinder.entitlements`），它不直接解压。
- 命令通过自定义 URL 的 `payload` 参数传递；选择项很多、URL 过长时，会自动改用系统命名粘贴板（NSPasteboard）传递，主程序读取后立即清空。
- 主应用不会读取 Finder 扩展的沙盒容器，因此不会再触发“Ez易压想访问其他 App 的数据”这个系统隐私提示。
- 命令传递完成后，主应用执行 7-Zip 并显示任务进度窗口。
- 因此即使 Ez易压主程序没有打开，右键操作也能在后台拉起一个只显示进度/结果的小窗口，而不必展示完整预览界面。
- 解压采用“先解到目标盘临时目录，再移动到最终目录”的方式，从而同时处理：
  - 压缩包只有一个顶层文件夹（保留该文件夹，不重复嵌套）；
  - 压缩包是扁平结构（创建一个以压缩包命名的新文件夹）；
  - 只解压了部分文件（只保留被选中的结构）。

### 构建细节

- 只用 Command Line Tools 中的 `swiftc` 手工编译 `.app` 与 `.appex`，不依赖 Xcode 工程。
- 扩展先签名，再签名外层 app；扩展必须带 App Sandbox entitlement 才会被 Finder Sync 注册。
- 7-Zip 从官方 26.05 源码构建，见 `scripts/build-7zip.sh`；再签名后放入 `Contents/Resources/7zz`。
- 默认使用 ad-hoc 签名，适合本机开发和使用。若要分发，请替换为 Developer ID 签名并 notarize：

```bash
CODESIGN_IDENTITY="Developer ID Application: ..." ./scripts/build.sh release
```

---

## 开发与验证

```bash
make test       # 用内置样例测试列表、测试、选择性解压
make samples    # 重新生成 Samples/*.zip / *.7z
make icon       # 重新生成 AppIcon.icns
make debug      # 未优化构建，带调试符号
```

内置诊断命令（不启动 GUI）：

```bash
build/Ez易压.app/Contents/MacOS/Ez易压 --list Samples/设计资料.zip
build/Ez易压.app/Contents/MacOS/Ez易压 --test Samples/设计资料.zip
build/Ez易压.app/Contents/MacOS/Ez易压 --extract Samples/设计资料.zip /tmp/out "设计资料/界面稿"
build/Ez易压.app/Contents/MacOS/Ez易压 --compress sevenZip /tmp/out.7z SomeFolder
build/Ez易压.app/Contents/MacOS/Ez易压 --double-click-status
build/Ez易压.app/Contents/MacOS/Ez易压 --set-double-click preview   # 测试后可用 system 恢复
```

应用内截图（用于文档）：

```bash
build/Ez易压.app/Contents/MacOS/Ez易压 --screenshot-welcome /tmp/welcome.png
build/Ez易压.app/Contents/MacOS/Ez易压 --screenshot Samples/设计资料.zip /tmp/preview.png
```

---

## 已知限制

- 当前构建为 Apple Silicon（arm64）。Intel Mac 需用源码重新构建 7-Zip 并重新编译应用。
- 使用 ad-hoc 签名，没有 Apple notarization；从网络传输到另一台 Mac 后可能被 Gatekeeper 拦截，需要右键“打开”或重新签名。
- 不支持在压缩包内直接添加、删除或移动文件（只做浏览、测试、选择性解压、创建新压缩包）；从预览拖拽也只能向外复制，不能拖进列表改写压缩包。
- 右键复制到剪贴板时，临时文件会保留到剪贴板被替换或 Ez易压下次启动时再清理，确保稍后在 Finder 中粘贴仍然有效。
- 元数据清理只影响 Ez易压新建的压缩包和 Ez易压的预览/解压；不会重写磁盘上已有的压缩包。
- 首次访问桌面、文稿或下载目录时，macOS 仍可能询问“文件与文件夹”访问权限；这是读取压缩包/写入解压结果所需的权限，与“访问其他 App 的数据”不同。
- 7-Zip 的密码通过命令行参数传给子进程；密码不会写入配置文件，但在操作进行的数秒内，本机进程列表可能看到该参数。对密码安全有更高要求时，建议后续改用专用 helper 并通过管道传递。
- Finder 扩展依赖系统“Finder 扩展”开关；某些企业 MDM 配置可能禁止用户启用第三方 Finder 扩展。
- 双击预览依赖 macOS 的默认打开方式；如果通过“显示简介 → 打开方式”或其他工具改掉，需要在设置中重新选择一次。
- 如果直接把 Ez易压拖到废纸篓，建议先在设置中关闭“在 Ez易压中打开预览”，否则压缩包的默认打开方式可能指向已删除的应用；使用 `scripts/uninstall.sh` 会自动恢复。
- 安装脚本会重启 Finder，以便新扩展立即加载；这会短暂关闭所有 Finder 窗口。

---

## 第三方组件

7-Zip 26.05，版权归 Igor Pavlov 所有，使用 GNU LGPL + unRAR license restriction。完整许可证见 `Vendor/Licenses/` 与 `THIRD_PARTY_NOTICES.md`。

Ez易压自身代码采用 MIT License，见 `LICENSE`。
