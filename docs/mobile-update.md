# Android 签名和升级验证

安装客户端见[Android 安装](install.md#android-客户端)。以下步骤用于构建和核对发布包。

## 构建

在 `client/mobile` 运行 `flutter pub get`。开发使用 `flutter build apk --debug`，发布使用 `flutter build apk --release`。构建前检查 `pubspec.yaml` 中的版本和构建号。

| 用途 | 应用 ID | 升级条件 |
| --- | --- | --- |
| Beta 和后续发布版 | `dev.rovin.rovin` | 沿用签名，递增 `versionCode` |
| 本地调试 | `dev.rovin.rovin.debug` | 仅用于调试 |
| 旧实验包 | `dev.yourradar.yourradar` | 可并存，安装新包后重新配对 |

[Gradle 配置](../client/mobile/android/app/build.gradle.kts) 从环境变量或本地 `client/mobile/android/key.properties` 读取签名参数。不要打印变量值或提交签名文件。

| 环境变量 | 本地属性 |
| --- | --- |
| `ROVIN_ANDROID_STORE_FILE` | `storeFile` |
| `ROVIN_ANDROID_STORE_PASSWORD` | `storePassword` |
| `ROVIN_ANDROID_KEY_ALIAS` | `keyAlias` |
| `ROVIN_ANDROID_KEY_PASSWORD` | `keyPassword` |

兼容旧的 `YOURRADAR_ANDROID_*` 变量。凭据缺失或不完整时应停止发布构建，不要改用调试签名。

## 发布前核对

1. 在 Android SDK Build Tools 环境运行 `apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk`。核对证书摘要与可信发布记录一致。首次发布需独立留存签名及恢复资料。
2. 用 `aapt dump badging build/app/outputs/flutter-apk/app-release.apk` 核对包名、版本、构建号和目标 ABI。分别测试新装、覆盖安装、启动与连接。
3. 核对 Release 附件名和校验清单。更新检查优先定位通用 APK，无法唯一确定时应打开发布页，不能任选一个架构包。
4. 在「设置 → 版本更新」检查版本。草稿不参与比较，已安装预发布版才比较预发布。下载由外部浏览器完成，安装需用户确认。私有仓库或服务不可用时，单凭“已是最新”不能验证线上更新。
