#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="TomoKoreMod"
VERSION="1.0"
RELEASE_DIR="$PROJECT_ROOT/release"
DIST_DIR="$PROJECT_ROOT/dist"
BUILD_DIR="$PROJECT_ROOT/build"
RELEASE_STAGE="$BUILD_DIR/release_stage"
APP_BUNDLE="$RELEASE_STAGE/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
BACKEND_DIR="$RESOURCES_DIR/backend"
APP_ICON="$PROJECT_ROOT/assets/app_icon/AppIcon.icns"
DMG_ROOT="$RELEASE_STAGE/dmg_stage"
DMG_PATH="$RELEASE_DIR/${APP_NAME}_${VERSION}.dmg"
LAUNCH_LOG="$HOME/Library/Logs/$APP_NAME/launch.log"

cd "$PROJECT_ROOT"

if [[ ! -f "$APP_ICON" ]]; then
  echo "App icon not found: $APP_ICON" >&2
  exit 1
fi

rm -rf "$DIST_DIR" "$BUILD_DIR" "$RELEASE_DIR"
mkdir -p "$RELEASE_DIR" "$MACOS_DIR" "$BACKEND_DIR" "$DMG_ROOT"

print_launch_failure_context() {
  echo "Staging app launch failed. Diagnostic context follows." >&2
  echo "== launch.log tail ==" >&2
  if [[ -f "$LAUNCH_LOG" ]]; then
    tail -n 100 "$LAUNCH_LOG" >&2 || true
  else
    echo "launch.log not found: $LAUNCH_LOG" >&2
  fi
  echo "== executable permissions ==" >&2
  ls -l "$MACOS_DIR" >&2 || true
  echo "== Info.plist executable ==" >&2
  /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$CONTENTS_DIR/Info.plist" >&2 || true
  echo "== recent system log ==" >&2
  log show --last 2m --style compact --predicate 'process == "TomoKoreMod" OR eventMessage CONTAINS "TomoKoreMod"' >&2 || true
}

validate_app_bundle() {
  test -f "$CONTENTS_DIR/Info.plist"
  /usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$CONTENTS_DIR/Info.plist" | grep -Eq "^$APP_NAME$"
  /usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$CONTENTS_DIR/Info.plist" | grep -Eq "^$APP_NAME$"
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$CONTENTS_DIR/Info.plist" | grep -Eq '^com\.tomokoremod\.app$'
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$CONTENTS_DIR/Info.plist" | grep -Eq '^AppIcon$'
  /usr/libexec/PlistBuddy -c 'Print :NSPrincipalClass' "$CONTENTS_DIR/Info.plist" | grep -Eq '^NSApplication$'
  /usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$CONTENTS_DIR/Info.plist" | grep -Eq '^13\.'
  test -x "$MACOS_DIR/$APP_NAME"
  test -f "$RESOURCES_DIR/AppIcon.icns"
  test -f "$RESOURCES_DIR/${APP_NAME}_${APP_NAME}.bundle/Resources/TomoKoreModLogo.png"
  test -f "$BACKEND_DIR/app/backend_bridge.py"
  test -f "$BACKEND_DIR/python_core/assets/DDSHeader.ugctex"
  test -f "$BACKEND_DIR/requirements.txt"
  test -f "$BACKEND_DIR/run.py"
}

smoke_test_staging_app() {
  rm -f "$LAUNCH_LOG"
  open -n "$APP_BUNDLE"
  sleep 3
  app_pid="$(pgrep -f "$APP_BUNDLE/Contents/MacOS/$APP_NAME" | head -n 1 || true)"
  if [[ -z "$app_pid" ]]; then
    print_launch_failure_context
    exit 1
  fi
  if ! grep -q 'SwiftUI window loaded' "$LAUNCH_LOG"; then
    print_launch_failure_context
    kill "$app_pid" >/dev/null 2>&1 || true
    exit 1
  fi
  echo "staging app open smoke test: pass"
  kill "$app_pid" >/dev/null 2>&1 || true
}

PYTHON_BOOTSTRAP="${PYTHON_BIN:-python3}"
if [[ ! -x "$PROJECT_ROOT/.venv/bin/python" ]]; then
  "$PYTHON_BOOTSTRAP" -m venv --system-site-packages "$PROJECT_ROOT/.venv"
fi
PYTHON_BIN="$PROJECT_ROOT/.venv/bin/python"

python_deps_ok() {
  "$PYTHON_BIN" - <<'PY'
import importlib.util
import sys

required = {
    "PIL": "Pillow",
    "numpy": "numpy",
    "zstandard": "zstandard",
}
missing = [package for module, package in required.items() if importlib.util.find_spec(module) is None]
if missing:
    print("Missing Python dependencies: " + ", ".join(missing), file=sys.stderr)
    sys.exit(1)
PY
}

bootstrap_python_deps_ok() {
  "$PYTHON_BOOTSTRAP" - <<'PY'
import importlib.util
import sys

required = {
    "PIL": "Pillow",
    "numpy": "numpy",
    "zstandard": "zstandard",
}
missing = [package for module, package in required.items() if importlib.util.find_spec(module) is None]
if missing:
    print("Missing bootstrap Python dependencies: " + ", ".join(missing), file=sys.stderr)
    sys.exit(1)
PY
}

seed_project_venv_from_runtime() {
  local runtime_python="$HOME/Library/Application Support/$APP_NAME/.venv/bin/python"
  if [[ ! -x "$runtime_python" ]]; then
    return 1
  fi

  local runtime_version project_version runtime_site project_site
  runtime_version="$($runtime_python - <<'PY'
import sys
print(f"{sys.version_info.major}.{sys.version_info.minor}")
PY
)"
  project_version="$($PYTHON_BIN - <<'PY'
import sys
print(f"{sys.version_info.major}.{sys.version_info.minor}")
PY
)"
  if [[ "$runtime_version" != "$project_version" ]]; then
    return 1
  fi

  runtime_site="$($runtime_python - <<'PY'
import site
print(site.getsitepackages()[0])
PY
)"
  project_site="$($PYTHON_BIN - <<'PY'
import site
print(site.getsitepackages()[0])
PY
)"
  mkdir -p "$project_site"

  local pattern package_path
  for pattern in PIL 'Pillow-*.dist-info' 'pillow-*.dist-info' numpy 'numpy-*.dist-info' zstandard 'zstandard-*.dist-info'; do
    for package_path in "$runtime_site"/$pattern; do
      if [[ -e "$package_path" ]]; then
        ditto "$package_path" "$project_site/$(basename "$package_path")"
      fi
    done
  done
}

if ! python_deps_ok; then
  if bootstrap_python_deps_ok; then
    rm -rf "$PROJECT_ROOT/.venv"
    "$PYTHON_BOOTSTRAP" -m venv --system-site-packages "$PROJECT_ROOT/.venv"
    PYTHON_BIN="$PROJECT_ROOT/.venv/bin/python"
  elif seed_project_venv_from_runtime; then
    true
  elif ! "$PYTHON_BIN" -m pip install -r requirements.txt; then
    echo "pip install failed; retrying with a venv that can reuse system site-packages." >&2
    rm -rf "$PROJECT_ROOT/.venv"
    "$PYTHON_BOOTSTRAP" -m venv --system-site-packages "$PROJECT_ROOT/.venv"
    PYTHON_BIN="$PROJECT_ROOT/.venv/bin/python"
  fi
fi
python_deps_ok || {
  echo "Python dependencies are unavailable. Install Pillow, numpy, and zstandard, then rerun this script." >&2
  exit 1
}
"$PYTHON_BIN" run.py bridge self-test
PYTHON_BIN="$PYTHON_BIN" bash scripts/test_all.sh

cd "$PROJECT_ROOT/swift_app"
swift build -c release
SWIFT_BIN_PATH="$(swift build -c release --show-bin-path)"
SWIFT_BINARY="$SWIFT_BIN_PATH/$APP_NAME"
if [[ ! -x "$SWIFT_BINARY" ]]; then
  echo "Swift release binary not found: $SWIFT_BINARY" >&2
  exit 1
fi
SWIFT_RESOURCES_BUNDLE="$SWIFT_BIN_PATH/${APP_NAME}_${APP_NAME}.bundle"
if [[ ! -d "$SWIFT_RESOURCES_BUNDLE" ]]; then
  echo "Swift resources bundle not found: $SWIFT_RESOURCES_BUNDLE" >&2
  exit 1
fi
cd "$PROJECT_ROOT"

cp "$SWIFT_BINARY" "$MACOS_DIR/$APP_NAME"
ditto "$SWIFT_RESOURCES_BUNDLE" "$RESOURCES_DIR/$(basename "$SWIFT_RESOURCES_BUNDLE")"
chmod +x "$MACOS_DIR/$APP_NAME"
if command -v strip >/dev/null 2>&1; then
  strip -Sx "$MACOS_DIR/$APP_NAME" || true
fi

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>com.tomokoremod.app</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

cp "$APP_ICON" "$RESOURCES_DIR/AppIcon.icns"

cp requirements.txt "$BACKEND_DIR/requirements.txt"
cp run.py "$BACKEND_DIR/run.py"
ditto app "$BACKEND_DIR/app"
ditto python_core "$BACKEND_DIR/python_core"
find "$BACKEND_DIR" -type d \( -name __pycache__ -o -name .venv -o -name .build -o -name data -o -name temp \) -prune -exec rm -rf {} +
find "$BACKEND_DIR" -type f \( -name '*.pyc' -o -name '.DS_Store' -o -iname '*.dll' -o -iname '*.pyd' \) -delete

cat > "$DMG_ROOT/README_使用说明.txt" <<'TXT'
TomoKoreMod 1.0 使用说明

安装：
1. 打开 TomoKoreMod_1.0.dmg。
2. 将 TomoKoreMod.app 拖到 Applications 文件夹。
3. 双击 TomoKoreMod.app 启动。

首次使用：
- 默认语言为中文。
- 默认主题为白天模式。
- 默认输出目录为系统桌面。
- 软件图标是 TomoKoreMod 蓝色图像处理图标。
- 应用数据、日志、素材库和 Python 运行环境会写入：~/Library/Application Support/TomoKoreMod/

如果转换提示缺少 Pillow、numpy 或 zstandard，请在设置页点击依赖安装/修复按钮。应用会在用户目录下创建独立 Python 环境，不会修改源码目录。

支持的转换模式：
- 纹理转 PNG：canvas、ugctex、canvas.zs、ugctex.zs 转 PNG。
- PNG/图片转原始对：输出 canvas 和 ugctex。
- PNG/图片转压缩对：输出 canvas.zs 和 ugctex.zs。

系统要求：
- macOS 13 或更高版本。
TXT

ditto "$APP_BUNDLE" "$DMG_ROOT/$APP_NAME.app"
ln -s /Applications "$DMG_ROOT/Applications"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
  codesign --force --deep --sign - "$DMG_ROOT/$APP_NAME.app" >/dev/null 2>&1 || true
fi

validate_app_bundle
smoke_test_staging_app

hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_ROOT" -ov -format UDZO "$DMG_PATH"
EXPECT_RELEASE_ARTIFACTS=1 PYTHON_BIN="$PYTHON_BIN" bash scripts/test_all.sh
bash scripts/clean_generated.sh

test -f "$DMG_PATH"
rm -rf "$RELEASE_DIR/$APP_NAME.app" "$RELEASE_DIR/README_使用说明.txt" "$RELEASE_DIR/dmg_stage" "$RELEASE_DIR"/*.rw.dmg "$RELEASE_DIR"/*.tmp.dmg "$RELEASE_STAGE"
test ! -d "$RELEASE_DIR/$APP_NAME.app"
test ! -d "$RELEASE_DIR/dmg_stage"
test ! -d "$RELEASE_STAGE"
if find "$RELEASE_DIR" -maxdepth 1 -type f ! -name "${APP_NAME}_${VERSION}.dmg" | grep -q .; then
  echo "Unexpected files found in release directory" >&2
  find "$RELEASE_DIR" -maxdepth 1 -type f -print >&2
  exit 1
fi
if find "$RELEASE_DIR" -mindepth 1 -maxdepth 1 -type d | grep -q .; then
  echo "Unexpected directories found in release directory" >&2
  find "$RELEASE_DIR" -mindepth 1 -maxdepth 1 -type d -print >&2
  exit 1
fi

printf 'Release DMG created: %s\n' "$DMG_PATH"
