# Mouse Panel App（鼠鼠面板 App）V1.2.3

Flutter 原生 App（iOS / Android），配合 [Mouse Panel](../README.md) 使用。
一个 App 可以登录任意部署了鼠鼠面板的服务器：登录页输入面板地址、用户名和密码即可管理。

> 版本说明：App 自身版本号是 **1.2.3**（不常更新）；它随 Mouse Panel 项目 **V1.2.3** 一起发布，
> Release 资产文件名里的 `v1.2.3` 是项目版本号。

## 功能

- **登录**：输入面板地址（如 `panel.example.com:8443`，不带 `https://` 也行）、用户名、密码。面板地址会被记住；会话有效期 30 天，密码不会保存在手机上。
- **仪表盘**：
  - 管理员：每台服务器的流量卡（本月/今日用量、额度、服务状态、证书到期），本机 + 各远程服务器的 VLESS / HY2 节点链接（一键复制）。
  - 普通用户：自己的本月/今日用量、各服务器的节点链接、自己的订阅链接。
- **用户管理（管理员）**：用户列表（带本月用量与状态），添加用户（返回一次性口令，交给新用户首次设置密码），改上限、到期时间、启停、改密码、改名、轮换凭证、复制订阅链接、删除用户。
- **节点链接（管理员）**：本机 + 各远程服务器的 VLESS / HY2 链接，轮换凭证。
- **设置**：面板地址与当前账号、面板改名（管理员）、改自己的密码/改名（普通用户）、修改管理员密码、退出登录。

音乐播放、流量预警（Telegram）等面板功能仍在网页版里，App 只做节点与用户管理。

## 连接要求

- 面板须是正常部署的 Mouse Panel（V1.2.3 或更新）。
- 手机要能直接访问面板地址（面板本身就是 HTTPS，Caddy 自动签证书）。
- 不需要额外配置：App 直接调面板现成的 REST API（见 `API.md`）。

## 自己编译

需要 Flutter SDK（stable，3.24+）和 Android SDK（API 36）。
**构建须在能正常跑 Gradle 的机器上进行**（Linux / macOS / Windows 或 CI）：
Gradle 守护进程靠 Java 的本地回环 socket 通信，某些沙箱/容器里这条
路不通，会报 `A new daemon was started but could not be connected to`，
这种环境下编不出 APK，换台机器即可。以 Linux 为例：

```bash
# 1. 装 Flutter（https://docs.flutter.dev/get-started/install）
# 2. 拉依赖
flutter pub get
# 3. 检查
flutter analyze
# 4. 打 Android APK（debug）
flutter build apk --debug
# 5. 打 release APK 与 AAB（需要签名，见下）
flutter build apk --release
flutter build appbundle --release
```

### Release 签名（Android）

Release 包需要签名密钥。第一次打包前：

```bash
keytool -genkey -v -keystore ~/mouse-panel-upload-key.keystore \
  -alias mouse-panel -keyalg RSA -keysize 2048 -validity 10000
```

然后在 `android/key.properties` 里写：

```properties
storePassword=<密钥库密码>
keyPassword=<密钥密码>
storeFile=<密钥库绝对路径>
keyAlias=mouse-panel
```

`android/key.properties` 与 `*.keystore` 不要进仓库（已在 `.gitignore` 里）。

### iOS

同一份代码也能编 iOS，但需要 macOS + Xcode，以及 Apple Developer 账号签名
（App Store 上架）或自签旁载（免费账号证书只有 7 天有效期）。
本项目不提供 iOS 安装包（IPA），只发 Android 包。

```bash
flutter build ipa --release   # 仅 macOS + Xcode
```

## 下载（GitHub Release）

不想自己编译的话，直接在 Mouse Panel 项目的
[Releases](https://github.com/drinksomewarmwater/Mouse-Panel/releases)
里下载：

| 文件 | 说明 |
| ---- | ---- |
| `mouse-panel-v1.2.3.apk` | Android 安装包（release，已签名） |
| `mouse-panel-v1.2.3-debug.apk` | Android 调试包（未签名，仅供测试） |
| `mouse-panel-v1.2.3.aab` | Android App Bundle（供 Play 商店上架） |
| `SHA256SUMS` | 上面各文件的 SHA256 校验值 |

只发 Android 包；iOS 不提供安装包（同一份代码能在 macOS 上编 IPA，
但需要 Mac + Xcode + Apple Developer 账号签名，免费自签证书只有 7 天）。

下载后核对 SHA256：

```bash
sha256sum -c SHA256SUMS
```

## 隐私

- App 只把面板地址与用户名存在手机本地（普通偏好设置），会话 cookie 存在系统加密存储里。
- 密码只在登录那一刻发给面板，之后不再保存、不再发送。
- 不含任何统计、上报或第三方 SDK；不向除你填的面板地址之外的任何服务器发请求。
