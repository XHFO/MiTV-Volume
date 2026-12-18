# 小米电视音量 · MiTV Volume

用 macOS 系统音量滑块和音量键控制小米 / Redmi 电视，并同步电视当前音量。音频由用户指定的本地输出设备播放，音量命令通过局域网发送。

**[第一次使用 · 安装、权限与操作图解](docs/GETTING_STARTED.md)** · [下载 Mac 版](https://github.com/XHFO/MiTV-Volume/releases) · [验证范围](docs/VALIDATION.md) · [第三方声明](THIRD_PARTY_NOTICES.md)

**小米电视音量 0.13.0，build 52** · [官网下载与图文教程](https://xhfo.net/projects/mitv-volume/)

Mac 安装包使用 Apple Development 签名，尚未经过 Apple 公证。当前构建需 macOS 26 或更新版本，桌面小组件面向 Apple Silicon。下载前请核对 [Releases](https://github.com/XHFO/MiTV-Volume/releases) 的版本号。若下载的是 **0.10.1**，请按[旧版入口](docs/GETTING_STARTED.md#volume)操作。该版有灯光小组件，尚无「新手引导」和主动切换电视输入的卡片。

## 先让音量键生效

1. **连接电视。** 先用 Mac 播放一段声音，确认电视能出声。记下「系统设置 → 声音 → 输出」里实际使用的设备名称。让电视与 Mac 接入同一局域网。
2. **打开应用。** 下载 `MiTV-Volume-版本号.zip`，解压后把「小米电视音量.app」拖入「应用程序」并打开。0.13.0 首次启动会打开「新手引导」，以后点击菜单栏的扬声器图标，展开「更多」，点第一项「显示新手引导」即可从头查看。
3. **搜索电视。** 点「允许并搜索电视」。如果 macOS 询问，请点「允许」。系统可能记住之前的选择，不再弹窗。读到电视音量后点「选择电视和输出设备」。未找到时可直接手填电视 IP，或检查「系统设置 → 隐私与安全性 → 本地网络」中的「小米电视音量」，然后点「重新搜索电视」。
4. **启用音量控制。** 在「电视与音频」选中电视和第 1 步记下的设备。暂停播放，点「启用音量控制」，按系统提示完成管理员授权。内置组件会自动配置，音频会短暂停顿。
5. **试一下。** 等面板出现「已同步」，用 Mac 音量键调低一档，再用电视遥控器调高。检查电视音量条与 Mac 滑块是否都跟随变化。

**只用音量键，到这里就完成了。** 基础功能无需电视端应用、ADB 或 Mac 辅助功能权限。遇到问题可查看[权限恢复](docs/GETTING_STARTED.md#permission)和[故障排查](docs/GETTING_STARTED.md#help)。

向导示例使用模拟设备数据。打开应用后依次完成以下三步。

<img src="docs/screenshots/0.13.0/network.png" alt="首次启动，允许搜索电视" width="226"> &nbsp; <img src="docs/screenshots/0.13.0/devices.png" alt="核对电视与实际音频输出，准备启用" width="226"> &nbsp; <img src="docs/screenshots/0.13.0/extras.png" alt="确认音量同步，按需连接 XH 光流" width="226">

## 安装或更新电视端

在「更多 → 电视端安装与更新」或「新手引导 → 可选功能」进入。用 U 盘安装无需调试权限。也可使用 Mac 上的 Android SDK Platform-Tools，临时开启电视 ADB 并确认后安装。应用只操作选中的电视，不自动卸载或降级。

**升级前请备份。** GitHub 公开版 XH 光流 0.6.0、0.6.2、0.6.3 与新版签名不同，无法覆盖安装。请先导出配置 JSON，确认备份后再手动迁移。卸载会清除本地数据，需重新配对和授权。

XH 光流从 0.6.7 起上报版本。连接后打开面板会定期查询 GitHub 正式版，有更新时显示入口。旧版需手动核对或在 Mac 检测。详见[电视端安装与更新步骤](docs/GETTING_STARTED.md#flow)。

## 按需设置

- [连接电视端 XH 光流](docs/GETTING_STARTED.md#flow)后，可读取当前输入并联动音频、窗口和灯光。电视端需要支持相应接口。
- [指定 Mac 接口](docs/GETTING_STARTED.md#source)后，菜单栏和「信号源切换」小组件把它固定在底部双宽位置，标注「本机」。勾号指向电视当前显示的输入。
- [设置备用音频和窗口归位](docs/GETTING_STARTED.md#away)。仅开启移动窗口时需要 Mac 辅助功能权限。
- [绑定灯光场景并添加小组件](docs/GETTING_STARTED.md#widgets)。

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
- 从菜单栏打开「新手引导」或直接设置电视、音频输出、同步等待、信号源、场景和登录自启。
- 可与电视端 [XH 光流](https://github.com/XHFO/XHFlow) 配合：选定电视后按同一局域网 IP **自动发现并自动配对**（私有伴侣协议，无需输入 token），读取信号源并为每个输入绑定场景预设。**需电视安装 XH 光流 0.6.3+**；连不上时可手动指定 IP，二维码仅作兜底。
- 「信号源切换」提供小号和中号桌面卡片。外接输入需 XH 光流 0.6.4+，返回电视主页需 0.6.6+ 并启用后台守护。菜单关闭时也会更新输入状态。
- **桌面小组件「流光溢彩」（macOS 26+）**：中号 / 小号可切换场景；右键编辑可绑定指定信号源；状态与菜单栏面板同步。
- 可隐藏菜单栏图标；再次打开应用恢复菜单入口。

## 连接与权限说明

系统音量滑块所需的音频组件内置在 Mac 应用中。首次启用或更新时由 macOS 提示管理员授权，安装位置为 `/Library/Audio/Plug-Ins/HAL/MiTVVolumeDriver.driver`。退出应用时，如果当前使用代理，会切回所选实际输出设备。

读写音量使用电视的局域网接口（端口 6095）。[XH 光流](https://github.com/XHFO/XHFlow) 通过端口 8768 提供信号源和灯光控制。应用优先按所选电视的 IP 自动配对。需要时可在「信号源设置」手动指定 XH 光流地址或使用二维码兜底。请在可信局域网内使用，并保护二维码中的配对凭据。

约每秒读取一次信号源，连续两次一致后进行联动。开启自动切音频后，读取失败、切换过渡或状态过期时暂停电视音量控制并保留当前音频输出。返回电脑输入时先读取电视音量，再恢复代理。用户在离开期间手动选择其他 Mac 音频设备会取消本次自动恢复。

当前信源编号面向 Redmi / 小米 `source_list_monitor_usbc` 一类配置（如 USB-C 为 `30`）。不同型号提供的接口可能不同。由旧版 ADB 方案升级后，需要在「信号源设置 → Mac 连接的接口」重新指定实际接线。

## 同步行为与限制

- 电视的 `volume/maxVolume` 决定实际刻度；Mac 显示比例，最终按电视整数档对齐。
- 优先尝试签名绝对音量设置，电视不支持时逐档发送音量按键并回读。确认每档生效后立即继续，正常路径不再额外等待 80 + 100 毫秒；回读未变化才等待 80 毫秒重查。跨越较多档位仍受电视逐档接口速度限制。
- 等待与追赶期间，Mac 滑块表示用户目标，不代表电视已到达该音量。达到目标或确认无法达到后再回写实际值。
- 已经发出的请求无法撤回；后续请求使用最新目标。启动和重连会丢弃旧目标，以电视当前音量为准。
- 音频在所选本地设备输出；本项目不通过网络传送音频。代理不再次衰减 PCM，实际音量由电视控制。
- 自动发现仅扫描本机已连接网络的所在 /24 范围，不跨 VLAN。电视能提供 MAC 身份时可在 IP 变化后重新识别；否则需重新选择。
- 现有 Proxy Audio Device 可以保留；本应用使用独立 UID。不要让两个代理互相选择为输出。
- 未做物理遥控器、长期稳定性、整机重启、所有电视固件及 Intel 真机的完整验收。

在面板顶部「切换信号源」点选 HDMI 1、HDMI 2、DP 或 USB-C。需要 XH 光流 0.6.4 及支持的系统播放器。Mac 只发送一次切换请求，等待电视两次确认。若 8 秒内未确认，请检查电视画面。「Mac 连接的接口」用于音频和窗口联动，切换画面不会改写它。

## 构建与测试

需要安装 Xcode 的 macOS 开发环境。信号源依赖电视端 XH 光流，本仓库不再打包 ADB。

```sh
swift test --disable-sandbox
./scripts/test-driver.sh
./scripts/test-menu-icons.sh
./scripts/build.sh
```

默认生成 `dist/MiTV-Volume-0.13.0.zip`。默认构建从 GitHub 按需获取电视端 APK。复现随附 APK 的发布包时，用 `XHFLOW_APK` 指定与校验值匹配的 0.6.7 安装包。可通过 `BUILD_DIR`、`DIST_DIR` 指定构建缓存与输出目录。构建不会安装系统音频组件。

目录：

- `Sources/VolumeCore`：协议、音量同步、XH 光流信号源 / 场景预设、小组件快照与深链逻辑。
- `Sources/MiTVVolume`：macOS 菜单栏玻璃控制面板、音频桥接、内置启用流程、XH 光流自动连接与小组件桥接。
- `Widget`：桌面「信号源切换」与「流光溢彩」WidgetKit 扩展（macOS 26+）。
- `Driver`：修改后的 Proxy Audio Device；原设置应用仅保留为上游源码，不参与交付。
- `Tests`：Swift 自动测试与实际 C++ 驱动入口测试。

## 来源

- 音频组件基于 [briankendall/proxy-audio-device](https://github.com/briankendall/proxy-audio-device)，基线 `d3d8c8c`，保留 [Unlicense](Driver/LICENSE) 及文件原有声明。
- 电视音量协议参考 [pengchujin/MiTV-Remote](https://github.com/pengchujin/MiTV-Remote)，参照 `bacb9f0`；本项目独立实现客户端，未打包该项目的遥控应用。
- 电视信号源与场景预设来自 [XHFO/XHFlow](https://github.com/XHFO/XHFlow)（电视端），通过其局域网配置接口读写；0.13.0 发布包随附同版 [XH 光流 0.6.7 APK](https://github.com/XHFO/XHFlow/releases/tag/v0.6.7) 和 [MIT 许可](Resources/XHFlow-LICENSE.txt)，用于用户确认后的电视端安装。

### 图标与外观（0.6.0 起）

应用图标采用紫色声波构图，由 Apple Icon Composer 的第 27 代 Liquid Glass 渲染，
通过 Xcode actool 生成原生资源和旧版 ICNS 回退。源文档位于 `Resources/AppIcon.icon`。

菜单“音频外观 → 设备图标”仅提供五种样式：
显示器、扬声器、耳机、电视、本机 Mac。选择自动保存。
分类只影响外观，不改变实际音频连接方式；本机 Mac 图标由运行电脑的机型决定。

名称由独立的自定义名称设置维护。0.3.6 音频组件让设备名称和数据源标签使用同一个用户名称，
修复控制中心把设备显示成 Speaker / Headphones 的问题。切换图标不会重置名称。
旧组件用户点击“更新音频图标支持…”即可通过应用内流程更新；macOS 会请求管理员授权，
音频会短暂中断。无需独立安装器。更新完成后可重新展开声音面板查看。

应用仍保留十二个已保存的分类值和相应 Core Audio 资源，避免旧设置被重排；
蓝牙、AirPlay 等不再作为新选项展示。若旧设置已选中一个已移除样式，菜单会暂时保留
该项并明确标注，直到用户自行选择其他样式。电视选项使用系统通用电视图标。
