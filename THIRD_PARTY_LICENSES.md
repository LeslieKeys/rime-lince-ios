# 第三方开源组件与许可声明 (Third-Party Licenses & Notices)

本项目 **猞猁拼音 iOS (`rime-lince-ios`)** 基于 **GNU General Public License v3.0 (`GPL-3.0-or-later`)** 开源发布，完整协议正文见仓库根目录 [LICENSE](LICENSE)。

## 上游项目与衍生来源

| 项目 | 仓库 | 许可协议 | 说明 |
| :--- | :--- | :--- | :--- |
| **猞猁拼音 Android** | [LIPiston/rime-lince-android](https://github.com/LIPiston/rime-lince-android) | `LGPL-2.1-or-later` | 直连 Rime 架构、纠错算法与交互设计上游 |
| **猞猁拼音方案词库** | [LIPiston/rime-lince](https://github.com/LIPiston/rime-lince) | `GPL-3.0-only` | 默认内置拼音方案、词库与 Lua 脚本 |
| **雾凇拼音** | [iDvel/rime-ice](https://github.com/iDvel/rime-ice) | `GPL-3.0-only` | 词库生态基础来源 |
| **Fcitx5 for Android** | [fcitx5-android/fcitx5-android](https://github.com/fcitx5-android/fcitx5-android) | `LGPL-2.1-or-later` | Android 前端生态来源 |
| **中州鹅 / Zhongzhou-Goose** | [SandyYuR/Zhongzhou-Goose](https://github.com/SandyYuR/Zhongzhou-Goose) | `LGPL-2.1-or-later` | Rime 直连引擎与前端改进参考 |

## 静态/源码编译的第三方依赖

以下依赖通过 `Native/librime-ios/build_ios.py` 从官方上游源码构建为 `Rime.xcframework`：

| 组件 | 上游仓库 | 许可协议 |
| :--- | :--- | :--- |
| **librime** | [rime/librime](https://github.com/rime/librime) / [SandyYuR/librime](https://github.com/SandyYuR/librime) | `BSD-3-Clause` |
| **librime-lua** | [hchunhui/librime-lua](https://github.com/hchunhui/librime-lua) | `BSD-3-Clause` |
| **librime-octagram** | [lotem/librime-octagram](https://github.com/lotem/librime-octagram) | `GPL-3.0` |
| **librime-predict** | [rime/librime-predict](https://github.com/rime/librime-predict) | `BSD-3-Clause` |
| **OpenCC** | [BYVoid/OpenCC](https://github.com/BYVoid/OpenCC) | `Apache-2.0` |
| **LevelDB** | [google/leveldb](https://github.com/google/leveldb) | `BSD-3-Clause` |
| **marisa-trie** | [s-yata/marisa-trie](https://github.com/s-yata/marisa-trie) | `BSD-2-Clause` / `LGPL-2.1` |
| **yaml-cpp** | [jbeder/yaml-cpp](https://github.com/jbeder/yaml-cpp) | `MIT` |
| **Lua 5.4** | [lua.org](https://www.lua.org/) | `MIT` |
| **Boost Headers** | [boost.org](https://www.boost.org/) | `BSL-1.0` |

## GPL-3.0 源码获取与重新构建说明

根据 GNU GPL v3.0 协议要求（及上游 LGPL-2.1 第 3 条转换条款），本仓库公开提供完整的 iOS 客户端源码、C++/Objective-C++ 直连桥接层源码，以及完整的第三方依赖与词库构建脚本（`Native/librime-ios/build_ios.py` 与 `Tools/bundle_ios.py`），任何用户均可自由修改、重新编译并分发。
