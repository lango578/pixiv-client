# Android 构建说明

本项目省略了二进制 `gradle-wrapper.jar`。生成方式：

```bash
# 用本机 Flutter 自动补齐所有原生脚手架（含 wrapper jar、mipmap 图标等）
flutter create --org com.example --project-name pixiv_client .
```

该命令会补齐标准模板文件，但**不会覆盖**我们已写的 `AndroidManifest.xml`、
`MainActivity.kt`、`PixivVpnService.kt`、`VpnPlugin.kt` 与 `build.gradle.kts`
中的自定义内容（建议先把这些文件备份，执行后 diff 确认）。

也可以从任意 Flutter 示例工程复制：
`<flutter>/examples/hello_world/android/gradle/wrapper/gradle-wrapper.jar`
到本目录 `android/gradle/wrapper/`。
