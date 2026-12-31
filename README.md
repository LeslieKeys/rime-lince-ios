<div align="center">

<img src="assets/lince-icon.png" alt="猞猁拼音 iOS" width="116" />

<h1>猞猁拼音 iOS (rime-lince-ios)</h1>

**离线、顺手、原生的 iOS Rime 中文输入法。**

将 [rime-lince-android](https://github.com/LIPiston/rime-lince-android) 与 [rime-lince](https://github.com/LIPiston/rime-lince) 完整移植到 iOS 平台，原生 SwiftUI + UIKit 多点触控键盘与直连 `librime` 引擎。

[功能特性](#-核心特性)｜[架构设计](#-架构总览)｜[安装与构建](#️-安装与从源码构建)｜[开源协议](#-开源协议与致谢)

<a href="https://github.com/LeslieKeys/rime-lince-ios/releases"><img src="https://img.shields.io/github/v/release/LeslieKeys/rime-lince-ios?style=flat-square&label=release&color=228B5B" height="20" alt="Release"></a>
<a href="https://github.com/LeslieKeys/rime-lince-ios/stargazers"><img src="https://img.shields.io/github/stars/LeslieKeys/rime-lince-ios?style=flat-square&color=yellow" height="20" alt="Stars"></a>
<a href="https://github.com/LeslieKeys/rime-lince-ios/issues"><img src="https://img.shields.io/github/issues/LeslieKeys/rime-lince-ios?style=flat-square" height="20" alt="Issues"></a>
<a href="https://github.com/LeslieKeys/rime-lince-ios/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-LGPL--2.1-blue?style=flat-square" height="20" alt="License"></a>
<img src="https://img.shields.io/badge/platform-iOS%2017%2B-black?style=flat-square&logo=apple&logoColor=white" height="20" alt="Platform">
<img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" height="20" alt="Swift">

</div>

> **隐私承诺：** 猞猁拼音 iOS 的输入引擎、词库、拼音纠错与上下文联想 **100% 在本机离线运行**，无任何网络请求与数据上传；进入密码框时自动关闭用户词频学习与上下文读取。

---

## ✨ 简介

**猞猁拼音 iOS (`rime-lince-ios`)** 是基于 [LIPiston/rime-lince-android](https://github.com/LIPiston/rime-lince-android) 与 [LIPiston/rime-lince](https://github.com/LIPiston/rime-lince) 的原生 iOS 移植版本。项目内置完整编译的 `librime`（含 `librime-lua`、`librime-octagram`、`librime-predict`、`OpenCC`、`LevelDB`、`marisa-trie`），通过无 IPC 开销的直连桥接层在键盘扩展内提供毫秒级响应。

键盘界面针对 iOS 17+ 与 iOS 26/27 圆角液态玻璃（Liquid Glass）视觉体系深度适配，采用原生 UIKit 多点触控按压层实现高速双手盲打零漏字。

---

## 🚀 核心特性

### ⌨️ 原生手感与零漏字输入
* **UIKit 多点触控即时触发**：26 键、符号键、功能键与退格键采用 `touchesBegan` + `isMultipleTouchEnabled` 原生触控视图，无按键间隙死区，边缘热区自适应向外扩展，双拇指高速交替连打不吞键、不漏字。
* **空格键光标触控板**：轻按空格上屏/输入空格；短按（`150ms`）或横向滑动（`12pt`）即无缝切换为光标移动模式，配合 Taptic Engine 细腻震动精准微调光标。
* **智能自适应按键**：自动识别宿主输入框的 `UIReturnKeyType`（自动切换为「发送 / 搜索 / 前往 / 完成 / 下一项 / 换行」）；空格旁内置一键 **简/繁转换** 与 **Emoji 面板**。
* **Apple 风格展开候选栏**：支持 4 列平滑懒加载分页，单指快速翻选长候选列表不卡顿。

### 🧠 完整 Rime 生态与离线智能
* **默认内置 `LIPiston/rime-lince` 完整词库**：开箱即用支持 **全拼（猞猁拼音）**、**自然码双拼**、**小鹤双拼**，支持双拼键位提示与拼音展开预览。
* **异步整段拼音纠错**：主路径 `<1ms` 即时出字，后台专用单线程防抖计算邻键误触与换位纠错，纠错候选以虚线下划线清晰标注。
* **离线接续联想与本机上下文定序**：支持上屏后离线联想（`predict.db`），以及基于本机前缀习惯的轻量级同音词重排（密码框自动禁用）。

### 📚 词库管理与安全备份
* **自定义词库导入与模板**：支持导入 `.txt` / `.tsv` / `.dict.yaml`，内置两种标准模板可一键导出编辑，支持单条快速添加并自动部署同步至键盘扩展。
* **安全备份与批量恢复**：一键导出/恢复设置、`custom_phrase.txt` 与全部 `*.userdb.txt` 用户词库快照（单次原生批处理恢复并自动重新部署），不覆盖底层方案二进制。

---

## 🏆 设计对比

| 特性 | 猞猁拼音 iOS | 常规 SwiftUI 键盘实现 |
| :--- | :--- | :--- |
| **高速双手打字** | ✅ 原生 UIKit `touchesBegan` + 边缘热区扩展，零漏字 | `Button` 抬手触发，快打易吞键、缝隙存在死区 |
| **引擎调用架构** | ✅ `DirectRimeBackend` 专用单线程直连 `librime` | 多线程竞争或高延迟 IPC |
| **词库与方案** | ✅ 内置 `LIPiston/rime-lince` 完整词库 + 自定义词库 | 需用户手动折腾配置文件 |
| **展开候选列表** | ✅ Apple 风格 4 列懒加载分页 | 全量渲染易卡顿 |
| **iOS 26/27 圆角适配** | ✅ 透明液态玻璃 + 禁用滚动边缘模糊遮挡 | 候选栏易被系统滚动边缘特效糊住 |
| **隐私安全** | ✅ 100% 离线，密码框自动禁用学习与上下文 | — |

---

## 🧩 架构总览

```text
rime-lince-ios/
├── LinceApp/                  # 主应用（首次欢迎引导、一键部署、词库管理、主题、备份、关于）
├── LinceKeyboard/             # iOS 键盘扩展（UIKit 多点触控键面 + SwiftUI 候选栏与抽屉）
├── Packages/LinceCore/        # 核心 Swift Package（DirectRimeBackend / LinceInputSession / 纠错 / 备份）
│   └── Sources/CDirectRime/   # C++ / Objective-C++ Rime 直连桥接层
├── Native/
│   ├── direct-rime/           # 跨平台直连 Rime C++ 引擎源码
│   └── librime-ios/           # iOS + macOS Rime.xcframework 自动化构建脚本
└── Tools/
    ├── bundle_ios.py          # 拉取并打包 LIPiston/rime-lince 词库资源包
    └── generate_xcodeproj.py  # 生成 LinceIME.xcodeproj
```

---

## 🛠️ 安装与从源码构建

### 系统要求
* **iOS 17.0+**（iPhone / iPad，支持 iOS 26/27 圆角键盘）
* 从源码构建需要：**macOS + Xcode 16+**、`Python 3`、`CMake`、`Ninja`

### 方式一：下载 Release IPA 侧载安装
1. 前往 [Releases](https://github.com/LeslieKeys/rime-lince-ios/releases) 下载最新版本的 `LinceApp-v*.ipa`。
2. 使用 AltStore / SideStore / Sideloadly / 巨魔等工具签名并安装到设备（注意同时签名 App 与 `LinceKeyboard` 扩展，并确保 App Group 一致）。
3. 打开「猞猁拼音」App 完成首次离线部署，在系统 **设置 → 通用 → 键盘 → 键盘 → 添加新键盘** 中启用「猞猁拼音」。

### 方式二：从源码编译（Xcode）

```bash
# 1. 克隆仓库
git clone https://github.com/LeslieKeys/rime-lince-ios.git
cd rime-lince-ios

# 2. 构建 librime 静态 XCFramework（含 lua / octagram / predict / opencc / leveldb）
python3 Native/librime-ios/build_ios.py

# 3. 拉取并打包内置 LIPiston/rime-lince 默认词库到 LinceApp/Resources/RimeBundle
python3 Tools/bundle_ios.py --sync-upstream

# 4. 打开 Xcode 工程，选择你的 Signing Team 后运行到真机或模拟器
open LinceIME.xcodeproj
```

运行 `LinceCore` 单元测试：

```bash
cd Packages/LinceCore && swift test
```

---

## 📜 开源协议与致谢

本项目基于 **[GNU Lesser General Public License v2.1 (LGPL-2.1-or-later)](LICENSE)** 开源发布。第三方组件与词库许可详情请参阅 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。

特别致谢：
* **[LIPiston](https://github.com/LIPiston)** — [rime-lince-android](https://github.com/LIPiston/rime-lince-android) 与 [rime-lince](https://github.com/LIPiston/rime-lince) 原作者
* **[SandyYuR](https://github.com/SandyYuR/Zhongzhou-Goose)** — 中州鹅 Rime 直连架构参考
* **[Rime](https://github.com/rime/librime)**、**[iDvel/rime-ice](https://github.com/iDvel/rime-ice)**、**[fcitx5-android](https://github.com/fcitx5-android/fcitx5-android)** 及所有开源社区贡献者

作者：**[LeslieKeys](https://github.com/LeslieKeys)**
