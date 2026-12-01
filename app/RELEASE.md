# 发布流程（GitHub Release）

App 与面板同版本号：V1.2.0。Release 挂在 Mouse Panel 项目下，
标题 `V1.2.0`，说明见项目根目录 `CHANGELOG.md` 里 V1.2.0 那一节。

> 版本说明：Release 的版本号是项目版本 **V1.2.0**；App 自身版本是 **1.0**
>（`app/pubspec.yaml` 的 `version: 1.0.0+1`，不常更新）。资产文件名里的
> `v1.2.0` 是 Release（项目）版本号，不是 App 版本号。

## 资产清单

每次发版时 Release 里应包含以下文件：

| 文件 | 来源 | 说明 |
| ---- | ---- | ---- |
| `mouse-panel-v1.2.0.apk` | `flutter build apk --release` | Android 安装包（release，已签名），手机直接装 |
| `mouse-panel-v1.2.0-debug.apk` | `flutter build apk --debug` | Android 调试包（未签名），仅供测试 |
| `mouse-panel-v1.2.0.aab` | `flutter build appbundle --release` | Android App Bundle（已签名），供 Google Play 上架 |
| `SHA256SUMS` | `sha256sum` 生成 | 上面三个文件的 SHA256 校验值 |

只发 Android 包。iOS 不提供安装包（同一份代码能在 macOS 上编 IPA，
但需要 Mac + Xcode + Apple Developer 账号签名，免费自签证书只有 7 天）。

版本号变化时把 `v1.2.0` 换成新项目版本号；资产文件名跟 Release（项目）版本走，
与 App 自身版本（`app/pubspec.yaml` 的 `version:`）无关。

## 打包步骤

```bash
cd app

# 1. 拉依赖、静态检查
flutter pub get
flutter analyze

# 2. Debug APK（不用签名）
flutter build apk --debug
cp build/app/outputs/flutter-apk/app-debug.apk \
   ../release/mouse-panel-v1.2.0-debug.apk

# 3. Release APK 与 AAB（需要签名，见 README.md 的签名一节）
flutter build apk --release
cp build/app/outputs/flutter-apk/app-release.apk \
   ../release/mouse-panel-v1.2.0.apk
flutter build appbundle --release
cp build/app/outputs/bundle/release/app-release.aab \
   ../release/mouse-panel-v1.2.0.aab

# 4. 生成校验文件
cd ../release
sha256sum mouse-panel-v1.2.0.apk \
           mouse-panel-v1.2.0-debug.apk \
           mouse-panel-v1.2.0.aab > SHA256SUMS
sha256sum -c SHA256SUMS   # 自验一遍
```

`release/` 目录只放发版资产，不进 git（已在 `.gitignore` 里）；
发版时把这几个文件手动传到 GitHub Release。

## 发 GitHub Release 的步骤

1. 先把项目改动推到 GitHub（面板 + App 一起，见项目 README 的推送方法）。
2. 在 GitHub 项目页点 Releases → Draft a new release。
3. Tag 填 `v1.2.0`（与版本号一致），标题 `V1.2.0`。
4. 说明贴 `CHANGELOG.md` 里 V1.2.0 那一节的内容。
5. 把 `release/` 里的 `mouse-panel-v1.2.0.apk`、
   `mouse-panel-v1.2.0-debug.apk`、`mouse-panel-v1.2.0.aab`、
   `SHA256SUMS` 四个文件拖进附件。
6. Publish release。

## 注意事项

- Release 签名密钥（`*.keystore` 与 `android/key.properties`）只留在打包的机器上，绝不进仓库、不进 Release 资产。
- 换了签名密钥后，手机上旧版 App 无法直接覆盖安装新版（须先卸载）；所以密钥要妥善保存，同一个应用一直用同一把。
- 只发 Android 包；iOS 不提供 IPA（需要 macOS + Xcode + Apple Developer 账号）。
