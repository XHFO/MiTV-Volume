# 小米电视音量 · MiTV Volume

用 macOS 系统音量滑块和音量键控制小米 / Redmi 电视，并同步电视当前音量。音频由用户指定的本地输出设备播放，音量命令通过局域网发送。

[下载安装包](https://github.com/XHFO/MiTV-Volume/releases) · [验证范围](docs/VALIDATION.md) · [第三方声明](THIRD_PARTY_NOTICES.md)

**源码版本 0.12.1，build 46**。当前构建需 macOS 26 或更新版本，桌面小组件面向 Apple Silicon。GitHub Releases 中的已发布版本可能较早。

在「信号源设置 → Mac 连接的接口」中选择电脑接入的端口。菜单栏和「信号源切换」小组件会将它固定在底部双宽位置，并标注「本机」。勾号表示电视正在显示的输入。电视切到游戏机后，点底部的本机卡片即可切回 Mac。

## 界面预览

以下是应用原生视图的示例截图。电视正在显示 HDMI 2，Mac 连接 DP。灯光卡片显示 HDMI 2 对应的游戏场景。

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/0.12.1/panel-dark.png"><img src="docs/screenshots/0.12.1/panel-light.png" alt="菜单栏 · 信号源，当前为 HDMI 2，双宽 DP 标有本机" width="328"></picture>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/0.12.1/input-medium-dark.png"><img src="docs/screenshots/0.12.1/input-medium-light.png" alt="信号源切换 · 中号，当前为 HDMI 2，双宽 DP 标有本机" width="344"></picture> &nbsp; <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/0.12.1/input-small-dark.png"><img src="docs/screenshots/0.12.1/input-small-light.png" alt="信号源切换 · 小号，当前为 HDMI 2，双宽 DP 标有本机" width="164"></picture>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/0.12.1/scene-medium-dark.png"><img src="docs/screenshots/0.12.1/scene-medium-light.png" alt="流光溢彩 · 中号，HDMI 2 绑定游戏场景" width="344"></picture> &nbsp; <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/0.12.1/scene-small-dark.png"><img src="docs/screenshots/0.12.1/scene-small-light.png" alt="流光溢彩 · 小号，HDMI 2 绑定游戏场景" width="164"></picture>

[官网项目页](https://xhfo.net/projects/mitv-volume/) · [全部浅色与深色截图](docs/screenshots/README.md)

## 功能

- 自动发现局域网电视，无需填写 IP；手动选择声音实际输出的音频设备。
- 使用系统滑块和音量键控制电视，空闲时将电视音量同步回 Mac。
- 自定义音频设备名称；默认使用「原设备名称（音量控制）」。
- 停止调整后再发送音量控制：可选立即、0.3、0.5（默认）、1、1.5、2 秒。连续操作重新计时，电视逐档追赶时不把电脑滑块拉回中间值。
- 电视切走电脑所在输入时，Mac 切到指定备用音频设备；切回后恢复。电脑输入和备用设备均可选择。
- 输出设备断开时隐藏代理，恢复连接后按此前状态恢复输出。
- 仅菜单栏应用，无主窗口和 Dock 图标；点击常驻图标打开玻璃质感控制面板，电视、输出设备、等待时间、信号源、场景预设及登录自启均在面板中设置，各分区带 SF Symbol 图标。
- 可与电视端 [XH 光流](https://github.com/XHFO/XHFlow) 配合：选定电视后按同一局域网 IP **自动发现并自动配对**（私有伴侣协议，无需输入 token），读取信号源并为每个输入绑定场景预设。**需电视安装 XH 光流 0.6.3+**；连不上时可手动指定 IP，二维码仅作兜底。
- 「信号源切换」提供小号和中号桌面卡片。外接输入需 XH 光流 0.6.4+，返回电视主页需 0.6.6+ 并启用后台守护。菜单关闭时也会更新输入状态。
- **桌面小组件「流光溢彩」（macOS 26+）**：中号 / 小号可切换场景；右键编辑可绑定指定信号源；状态与菜单栏面板同步。
- 可隐藏菜单栏图标；再次打开应用恢复菜单入口。

## 安装与设置

1. 在 [Releases](https://github.com/XHFO/MiTV-Volume/releases) 下载 ZIP，解压后把 `MiTV Volume.app` 放入「应用程序」。
2. 打开应用，允许局域网访问。点击菜单栏扬声器图标，在菜单里选择自动发现的电视及实际音频输出设备。
3. 点击「启用所选电视和设备」。首次启用需要 macOS 管理员授权，声音会短暂中断；应用会自动配置内置音频组件并等待它就绪。
4. 启用后使用系统音量滑块或音量键。设置中的名称和同步等待时间会自动保存。

只有一个 Mac 应用，无需另下安装包或手动安装驱动。系统滑块所需的 HAL 组件内置在应用中，首次启用仍需系统授权；组件安装位置为 `/Library/Audio/Plug-Ins/HAL/MiTVVolumeDriver.driver`。

应用始终在后台运行，不弹主窗口。隐藏菜单栏图标后，再次打开应用即可恢复菜单入口。退出应用时，如果当前使用代理，会切回所选实际输出设备。

### 电视信号源自动切换

在控制面板选择电视后，应用会用**同一局域网 IP**连接电视端 [XH 光流](https://github.com/XHFO/XHFlow)（端口 8768），并通过私有伴侣协议**自动配对、持久保存凭证**，无需粘贴二维码。请安装 **XH 光流 0.6.3+**，并保证配置后台可用。若音量发现的 IP 与 XH 光流不一致，可在「电视信号源」里**手动指定 IP**；仅当旧版电视无法自动配对时，才用二维码/剪贴板兜底。

然后选择「电脑使用的电视输入」，再开启「切走时自动切换音频」，并选择备用音频设备。

这项功能读取 XH 光流 `GET /api/status` 中的 `inputSource` / `inputsSupported`，不依赖拔线，**不再使用 ADB 或电视网络调试**。服务未开或固件未提供接口列表时，应用显示失败状态，不会猜测信号源。

连接成功后可在「场景预设」为每个信号源选择场景：观影、游戏、办公、夜间、全关。信号源名称与图标可在面板内点击修改（仅本机显示）。写入走电视端配置接口（editor → config → apply）；若电视端同步关闭，仅保存绑定，开启同步后生效。未安装 / 未连接 XH 光流时无法使用场景预设与信号源自动切换。

约每秒读取一次，连续两次一致后进行切换。读取失败、切换过渡或状态过期时暂停电视音量控制并保留当前音频输出。返回电脑输入时先读取电视音量，再恢复代理；用户在离开期间手动选择其他 Mac 音频设备会取消此次自动恢复。

可选开启「电视切离电脑输入时移动窗口」：当稳定确认电视已不在所设电脑输入后，把其它屏幕上的普通窗口全部移到**用户指定的显示器**（默认内置屏）；**切离期间新开窗口也会持续归位**。可同时开启切回电脑输入后恢复位置。需要系统「辅助功能」权限；全屏游戏窗口不在 v1 保证范围内。**台前调度**会接管窗口落点与条带布局，与 Accessibility 搬窗冲突明显：开启台前时应用仅在切源瞬间搬一次，新窗口仍可能出现在台前当前屏；更稳的用法是关掉台前调度或把相关窗口留在目标显示器。

当前信源编号面向 Redmi / 小米 `source_list_monitor_usbc` 一类配置（例如 USB-C 为 `30`）。不同机型标签可能不同。从 0.6.x 升级后，旧的 ADB 输入 ID 会自动清除，需重新选择电脑输入。**Type-C → 游戏输入 → Type-C 的完整真实往返验收尚未完成**，详见[验证记录](docs/VALIDATION.md)。

## 同步行为与限制

- 电视的 `volume/maxVolume` 决定实际刻度；Mac 显示比例，最终按电视整数档对齐。
- 优先尝试签名绝对音量设置，电视不支持时逐档发送音量按键并回读。确认每档生效后立即继续，正常路径不再额外等待 80 + 100 毫秒；回读未变化才等待 80 毫秒重查。跨越较多档位仍受电视逐档接口速度限制。
- 等待与追赶期间，Mac 滑块表示用户目标，不代表电视已到达该音量。达到目标或确认无法达到后再回写实际值。
- 已经发出的请求无法撤回；后续请求使用最新目标。启动和重连会丢弃旧目标，以电视当前音量为准。
- 音频在所选本地设备输出；本项目不通过网络传送音频。代理不再次衰减 PCM，实际音量由电视控制。
- 自动发现仅扫描本机已连接网络的所在 /24 范围，不跨 VLAN。电视能提供 MAC 身份时可在 IP 变化后重新识别；否则需重新选择。
- 现有 Proxy Audio Device 可以保留；本应用使用独立 UID。不要让两个代理互相选择为输出。
- 未做物理遥控器、长期稳定性、整机重启、所有电视固件及 Intel 真机的完整验收。

在「电视信号源 → 切换电视输入」点选 HDMI 1、HDMI 2、DP 或 USB-C。需要 XH 光流 0.6.4 及支持的系统播放器。Mac 只发送一次切换请求，等待电视两次确认。若 8 秒内未确认，请检查电视画面。「Mac 连接的接口」用于音频和窗口联动，切换画面不会改写它。

## 构建与测试

需要安装 Xcode 的 macOS 开发环境。信号源依赖电视端 XH 光流，本仓库不再打包 ADB。

```sh
swift test --disable-sandbox
./scripts/test-driver.sh
./scripts/test-menu-icons.sh
./scripts/build.sh
```

默认生成 `dist/MiTV-Volume-0.12.1.zip`。可通过 `BUILD_DIR`、`DIST_DIR` 指定构建缓存与输出目录。构建不会安装系统音频组件。

目录：

- `Sources/VolumeCore`：协议、音量同步、XH 光流信号源 / 场景预设、小组件快照与深链逻辑。
- `Sources/MiTVVolume`：macOS 菜单栏玻璃控制面板、音频桥接、内置启用流程、XH 光流自动连接与小组件桥接。
- `Widget`：桌面「流光溢彩」WidgetKit 扩展（macOS 26+）。
- `Driver`：修改后的 Proxy Audio Device；原设置应用仅保留为上游源码，不参与交付。
- `Tests`：Swift 自动测试与实际 C++ 驱动入口测试。

## 来源

- 音频组件基于 [briankendall/proxy-audio-device](https://github.com/briankendall/proxy-audio-device)，基线 `d3d8c8c`，保留 [Unlicense](Driver/LICENSE) 及文件原有声明。
- 电视音量协议参考 [pengchujin/MiTV-Remote](https://github.com/pengchujin/MiTV-Remote)，参照 `bacb9f0`；本项目独立实现客户端，未打包该项目的遥控应用。
- 电视信号源与场景预设来自 [XHFO/XHFlow](https://github.com/XHFO/XHFlow)（电视端），通过其局域网配置接口读写；本应用不打包 XH 光流。

### 图标与外观（0.6.0 起）

应用图标采用紫色声波构图，由 Apple Icon Composer 的第 27 代 Liquid Glass 渲染，
通过 Xcode actool 生成原生资源和旧版 ICNS 回退。源文档位于 `Resources/AppIcon.icon`。

菜单“音频设备外观 → 设备图标”仅提供五种样式：
显示器、扬声器、耳机、电视、本机 Mac。选择自动保存。
分类只影响外观，不改变实际音频连接方式；本机 Mac 图标由运行电脑的机型决定。

名称由独立的自定义名称设置维护。0.3.6 音频组件让设备名称和数据源标签使用同一个用户名称，
修复控制中心把设备显示成 Speaker / Headphones 的问题。切换图标不会重置名称。
旧组件用户点击“更新音频图标支持…”即可通过应用内流程更新；macOS 会请求管理员授权，
音频会短暂中断。无需独立安装器。更新完成后可重新展开声音面板查看。

应用仍保留十二个已保存的分类值和相应 Core Audio 资源，避免旧设置被重排；
蓝牙、AirPlay 等不再作为新选项展示。若旧设置已选中一个已移除样式，菜单会暂时保留
该项并明确标注，直到用户自行选择其他样式。电视选项使用系统通用电视图标。
