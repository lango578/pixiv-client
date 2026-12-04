#!/usr/bin/env bash
# 一键构建 Release APK（面向普通环境：无沙箱删除拦截）。
# 前置：Flutter 3.22+、JDK 17、Android SDK 35。
# 用法：bash build_apk.sh
set -e
cd "$(dirname "$0")"

FLUTTER="${FLUTTER:-flutter}"

echo "==> 环境"
"$FLUTTER" --version

echo "==> 写入 SDK 路径（按实际机器调整，或手动编辑 android/local.properties）"
if [ -n "${ANDROID_HOME:-}" ]; then
  printf 'sdk.dir=%s\nflutter.sdk=%s\n' \
    "$ANDROID_HOME" "$("$FLUTTER" sdk-path 2>/dev/null || echo '')" > android/local.properties
fi

echo "==> 拉依赖"
"$FLUTTER" pub get

echo "==> 构建 Release APK"
"$FLUTTER" build apk --release

APK="build/app/outputs/flutter-apk/app-release.apk"
if [ -f "$APK" ]; then
  echo "==> 构建成功：$(pwd)/$APK"
  ls -lh "$APK"
else
  echo "!! 未找到 APK，请检查上方日志"
  exit 1
fi
