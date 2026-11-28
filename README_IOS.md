# CloudPiano iOS（非越狱 CoreMIDI 版）

由 Android 版 CloudPiano 1.4.4 全量迁移，采用 **SwiftUI + 原生 C 核心 + CoreMIDI** 架构，无需越狱，支持 Xcode 直接自签安装运行。

## 核心能力

- **CoreMIDI 虚拟源 + 端口直连**：自动创建名为 `CloudPiano MIDI` 的虚拟输出源，同时枚举系统内所有钢琴 App 的 MIDI 接收端口（支持广播或定向单端口发送）。
- **后台静音保活（不抢声）**：通过 `AVAudioSession(.playback, options: [.mixWithOthers])` 在切到目标钢琴 App 后持续稳定发送 MIDI 音符，并支持下拉控制中心切歌/暂停。
- **原生 C 核心复用**：`NativeCore/` 完整复用 RFC 8439 ChaCha20-Poly1305 + HKDF-SHA256 加密保险库（OSS 签名密钥不落明文）、原生 QDP1 极速解析器与微秒级批次调度器。
- **防吞音与演奏微调**：支持非阻塞定时 Note Off、同音连击先行释放、暂停/停止自动发送 All Notes Off (CC 123)、按键时长（15~120ms）、和弦错峰（0~18ms）、拟人微抖、点按/齐按/长按、多指和弦、升八度与 0.25x~3.0x 变速。
- **8 套液态毛玻璃主题 + 水波纹切换动画** & 设置页「曲库与版本 → 关于 — 听闻」。

## 编译与运行

1. 用 Xcode 15+ 直接打开 `CloudPiano.xcodeproj`，选择共享 scheme `CloudPiano`（`CloudPiano.xcodeproj` 是唯一工程源，原先可选的 `project.yml` 已删除，避免两份配置漂移）。
2. 在 Signing & Capabilities 中选择你的 Apple 开发者账号 / 个人免费证书，连接真机点击 Run。
3. **内置曲库**：`CloudPiano/Resources/index.bin` 与 `scores.qdz` 已加入 target，打包后随 App 一起安装，无需手动配置；
   - 需要替换/更新时：通过 iOS「文件」App 把新的 `index.bin`、`scores.qdz` 拖入「我的 iPhone → 云弹琴」目录，或在 App「概览」页点「检查更新」在线拉取。

### 工程说明（可维护性相关）

- **单一工程源**：`CloudPiano.xcodeproj`（手写 pbxproj）。新增源文件/资源请直接改 pbxproj 并加入对应 build phase。
- **共享 scheme**：`CloudPiano.xcodeproj/xcshareddata/xcschemes/CloudPiano.xcscheme`，因此 `xcodebuild -scheme CloudPiano`（含 `archive`）在命令行与 CI 中都可用。
- **App 图标**：`CloudPiano/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`（1024×1024 不透明 PNG，深浅主题通用）。图标由 `tools/make_icon.py` 生成（配色取自 `CloudPiano/Theme/GlassTheme.swift` 主题 0「极光墨青」），需要改设计时运行 `python3 tools/make_icon.py`（依赖 Python 3 + Pillow + numpy）。
- **签名**：工程为 `CODE_SIGN_STYLE = Automatic` 且未写死 `DEVELOPMENT_TEAM`，本地真机运行请在 Xcode 的 Signing & Capabilities 里自行选择 Team；CI 一律关闭签名，产出未签名 IPA。
- **Bundle ID**：默认 `com.db.cloudpiano`，可通过工作流输入 `bundle_id` 覆盖；自签安装时建议换成你自己账号下唯一的反域名。

## 连接钢琴 App 步骤

1. 先打开你的目标钢琴软件，在它的设置中开启 MIDI 输入（若可选端口，选择 `CloudPiano MIDI`）。
2. 打开云弹琴，在「概览」或「演奏台」确认端口状态，可点「测试发送 C4」或直接点可视化琴键确认对方已发声。
3. 选好曲子点播放（可开启 1.5s/3.0s 倒计时），切回钢琴软件即可自动演奏。

## GitHub Actions 打包 IPA

仓库内置工作流 [`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml)：在 `macos-15` 运行器上用最新 Xcode 编译 Release（`arm64` / iOS 15.0+）并打包成 IPA。

触发方式：

- **手动**：Actions → Build IPA → Run workflow，可覆盖 `PRODUCT_BUNDLE_IDENTIFIER` / 版本号 / build 号（留空用工程默认值）；
- **打标签**：推送 `v*` 标签（如 `v1.4.4`）自动构建，并把 IPA 附加到同名 Release。

产物：`CloudPiano-<版本>-<build>-unsigned.ipa`（Artifact 保留 30 天），结构为 `Payload/CloudPiano.app`，已内置 `index.bin` + `scores.qdz` 曲库。

### 安装

产物是**未签名 IPA**，需要自签后再装到真机：

1. 用 爱思助手 / 轻松签 / Sideloadly / AltStore，配合自己的 Apple ID 或开发者证书对 IPA 重签；
2. 设备支持巨魔商店（TrollStore）时可直接安装；
3. 免费 Apple ID 自签有效期 7 天，开发者证书 1 年。

> 当前工作流只产出未签名 IPA（无开发者证书）。若需要在 CI 内直接产出已签名的 IPA，把 `p12` 证书 + 密码 + `mobileprovision` 描述文件存入仓库 Secrets，并在工作流中追加导入钥匙串与重签步骤即可。
