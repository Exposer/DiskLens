#!/bin/bash
# 编译并打包成 DiskLens.app,可拖进「应用程序」
set -euo pipefail
cd "$(dirname "$0")"
# 版本号只在这里写一处:Info.plist 和最后的提示都用它
VERSION="1.3"
# 编译产物放在 iCloud 同步范围之外:项目在 Documents 里时,.build 里成千上万个文件被同步会让编译慢到卡住
BUILD_DIR="${DISKLENS_BUILD_DIR:-$HOME/Library/Caches/disklens-build}"
swift build -c release --scratch-path "$BUILD_DIR"
# 先在临时目录里组装并签名:项目放在 Documents / iCloud 里时,File Provider 会给 .app 目录加上
# 清不掉的扩展属性,导致 codesign 报 "detritus not allowed"。签完再拷回项目目录。
OUT=DiskLens.app
STAGE="$(mktemp -d)"
APP="$STAGE/DiskLens.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD_DIR/release/DiskLens" "$APP/Contents/MacOS/DiskLens"

# 由 Resources/AppIcon.png (1024x1024) 生成 AppIcon.icns
ICONSET="$STAGE/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
# build 号 = git 提交数:每次提交自动 +1,在「关于 DiskLens」里显示为 版本号 (build 号)
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 0)
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>DiskLens</string>
  <key>CFBundleIdentifier</key><string>local.disklens</string>
  <key>CFBundleName</key><string>DiskLens</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <!-- 文件夹拖到 Dock 图标上 / 右键「打开方式」就能扫描 -->
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Folder</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSItemContentTypes</key><array><string>public.folder</string></array>
    <key>LSHandlerRank</key><string>Alternate</string>
  </dict></array>
  <!-- Finder 右键 →「服务」→「用 DiskLens 扫描」:对应 AppDelegate.scanFolders -->
  <key>NSServices</key><array><dict>
    <key>NSMenuItem</key><dict><key>default</key><string>用 DiskLens 扫描 (Scan with DiskLens)</string></dict>
    <key>NSMessage</key><string>scanFolders</string>
    <key>NSPortName</key><string>DiskLens</string>
    <key>NSSendFileTypes</key><array><string>public.folder</string></array>
  </dict></array>
</dict></plist>
EOF
xattr -cr "$APP"
# 签名:默认是临时(ad-hoc)签名,但这样每次打包的“指定要求”都是这一份二进制的哈希,
# 系统会把新包当成另一个程序,之前授予的「完全磁盘访问权限」就失效了(扫描会少算受保护的目录)。
# 想让权限只授予一次:用固定证书签名,例如
#   DISKLENS_SIGN_IDENTITY="<证书的 SHA-1 哈希>" ./make_app.sh
# 可用的证书和哈希见 `security find-identity -v -p codesigning`。
# 用哈希而不是名字:钥匙串里有多份同名证书时,按名字签名会报 "ambiguous"。
SIGN_ID="${DISKLENS_SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_ID" "$APP"
if [ "$SIGN_ID" = "-" ]; then
  echo "提示: 使用的是临时签名,每次重新打包后都需要重新授予「完全磁盘访问权限」。设置 DISKLENS_SIGN_IDENTITY 可避免。"
fi
# 到这里新包已经组装并签好名,才替换掉旧的(以前一开始就删,签名失败时连旧包都没了)
rm -rf "$OUT"
ditto --norsrc --noextattr "$APP" "$OUT"
rm -rf "$STAGE"
echo "完成: $(pwd)/$OUT  (版本 $VERSION, build $BUILD)"
