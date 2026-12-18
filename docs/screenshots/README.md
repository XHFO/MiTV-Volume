# 软件截图

## 0.13.0 新手引导

用应用的 SwiftUI 视图和示例数据单独渲染，仅截取「更多」菜单和引导界面。实际授权对话框由 macOS 显示。

- [更多 → 显示新手引导](0.13.0/entry.png)
- [电视端安装与更新](0.13.0/tv-install.png)
- [首次启动，允许搜索电视](0.13.0/network.png)
- [未找到电视，手动填 IP 或重试](0.13.0/no-tv.png)
- [本地网络被拒绝，去系统设置恢复权限](0.13.0/denied.png)
- [核对电视与实际音频输出，准备启用](0.13.0/devices.png)
- [确认音量同步，按需连接 XH 光流](0.13.0/extras.png)
- [取消管理员授权后，保留选择并重试](0.13.0/retry.png)

## 0.12.1 信号源与灯光

使用独立 macOS 窗口加载应用的 SwiftUI 卡片，按窗口编号截取。示例状态为 HDMI 2 正在显示，DP 连接本机，游戏场景已选中。保留卡片范围，未截入桌面或用户窗口。小组件实际背景随系统外观而变化。

| 卡片 | 浅色 | 深色 |
|---|---|---|
| 菜单栏 · 信号源 | [查看](0.12.1/panel-light.png) | [查看](0.12.1/panel-dark.png) |
| 信号源切换 · 中号 | [查看](0.12.1/input-medium-light.png) | [查看](0.12.1/input-medium-dark.png) |
| 信号源切换 · 小号 | [查看](0.12.1/input-small-light.png) | [查看](0.12.1/input-small-dark.png) |
| 流光溢彩 · 中号 | [查看](0.12.1/scene-medium-light.png) | [查看](0.12.1/scene-medium-dark.png) |
| 流光溢彩 · 小号 | [查看](0.12.1/scene-small-light.png) | [查看](0.12.1/scene-small-dark.png) |

## 历史 · 0.9.0 控制面板

- 文件：`panel-v0.9.0-light.png`、`panel-v0.9.0-dark.png`、`panel-duo-v0.9.0.png`
- 内容：菜单栏玻璃面板（音量同步、电视输出、流光溢彩场景、分区入口）；浅色 / 深色各一张。
- 采集：本机运行正式面板，置于真实桌面壁纸之上截取，保留 Liquid Glass 折射。
- 展示：仓库 README 与 XHFO.NET 首页使用同一对 PNG；官网路径为 `/projects/mitv-volume/assets/panel-v0.9.0-light.png` 与 `panel-v0.9.0-dark.png`。

截图记录当时的面板状态，不代表所有硬件、信号源往返及长期稳定性已通过验证。当前验证范围以 [`../VALIDATION.md`](../VALIDATION.md) 为准。

## 历史：0.5.0 设置窗

- 文件：`settings-v0.5.0.png`
- 采集日期：2026-11-24
- 来源：本机实际运行的 `MiTV Volume.app`，版本 0.5.0（构建 6）。
- 内容：音频输出设备、设备名称、同步等待、信号源及备用音频设备设置。
- 说明：0.6.0 起改为仅菜单栏操作；此图仅作历史对照。
