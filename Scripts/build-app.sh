#!/bin/bash
set -euo pipefail

# 构建 Apple 芯片和 Intel 通用的应用，先验证暂存产物，再替换上次生成的同名文件。
project_dir=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$project_dir"
dist_dir="$project_dir/dist"
app_name="词隙.app"
archive_name="词隙-macOS-universal.zip"
bundle_id="local.wordbar.WordBar"
mkdir -p "$dist_dir"

# 留给其他文件的输出目录也可复用，只替换本应用的历史产物。
for name in "$app_name" "$archive_name"; do
    if [[ -L "$dist_dir/$name" ]]; then
        echo "输出位置是符号链接，请移开后重试：$dist_dir/$name" >&2
        exit 1
    fi
done
if [[ -e "$dist_dir/$app_name" ]]; then
    previous_id=$(plutil -extract CFBundleIdentifier raw "$dist_dir/$app_name/Contents/Info.plist")
    if [[ "$previous_id" != "$bundle_id" ]]; then
        echo "输出目录已有同名的其他应用：$dist_dir/$app_name" >&2
        exit 1
    fi
fi

if [[ -e "$dist_dir/$archive_name" ]]; then
    previous_id=$(tar -xOf "$dist_dir/$archive_name" "$app_name/Contents/Info.plist" | plutil -extract CFBundleIdentifier raw -)
    if [[ "$previous_id" != "$bundle_id" ]]; then
        echo "输出目录已有其他同名压缩包：$dist_dir/$archive_name" >&2
        exit 1
    fi
fi

work_dir=$(mktemp -d "$dist_dir/.wordbar-release.XXXXXXXX")
# 只清理由本次脚本创建的暂存目录；意外中断发布时恢复原有应用。
cleanup() {
    if [[ -d "$work_dir/previous.app" && ! -e "$dist_dir/$app_name" ]]; then
        mv "$work_dir/previous.app" "$dist_dir/$app_name"
    fi
    rm -rf "$work_dir"
}
trap cleanup EXIT

# 两种架构可能使用同一构建输出目录，因此在下一轮之前保留已编译的可执行文件。
for architecture in arm64 x86_64; do
    swift build -c release --arch "$architecture" --only-use-versions-from-resolved-file --product WordBar
    bin_dir=$(swift build -c release --arch "$architecture" --show-bin-path)
    lipo "$bin_dir/WordBar" -verify_arch "$architecture"
    cp "$bin_dir/WordBar" "$work_dir/WordBar-$architecture"
done
app="$work_dir/$app_name"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
lipo -create "$work_dir/WordBar-arm64" "$work_dir/WordBar-x86_64" -output "$app/Contents/MacOS/WordBar"
chmod 755 "$app/Contents/MacOS/WordBar"
cp Packaging/Info.plist "$app/Contents/Info.plist"
for language in zh-Hans en; do
    ditto "Packaging/$language.lproj" "$resources/$language.lproj"
done
ditto "$bin_dir/WordBar_WordBarCore.bundle" "$resources/WordBar_WordBarCore.bundle"
cp .build/checkouts/swift-fsrs/LICENSE "$resources/FSRS-LICENSE.txt"

# 各尺寸从同一份矢量绘制代码生成，系统能根据 Finder 和屏幕密度选择合适的图标。
swift Packaging/MakeIcon.swift "$work_dir/WordBar.iconset"
iconutil -c icns "$work_dir/WordBar.iconset" -o "$resources/WordBar.icns"

# 先验证资源包和可执行文件，再验证签名与 ZIP 实际解压后的应用。
plutil -lint "$app/Contents/Info.plist"
for architecture in arm64 x86_64; do
    lipo "$app/Contents/MacOS/WordBar" -verify_arch "$architecture"
    minimum=$(xcrun vtool -arch "$architecture" -show-build "$app/Contents/MacOS/WordBar" | awk '$1 == "minos" {print $2}')
    if [[ "$minimum" != "13.0" ]]; then
        echo "$architecture 可执行文件的最低系统版本不符合 Info.plist：$minimum" >&2
        exit 1
    fi
done
word_files="$resources/WordBar_WordBarCore.bundle"
if [[ -d "$word_files/Contents/Resources" ]]; then
    word_files="$word_files/Contents/Resources"
fi
for file in daily.tsv cet4.tsv cet6.tsv pronunciations.tsv VOCABULARY-NOTICES.txt CET-LICENSE.txt PRONUNCIATION-NOTICES.txt; do
    test -s "$word_files/$file"
done
test -s "$resources/FSRS-LICENSE.txt"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"

archive="$work_dir/$archive_name"
ditto -c -k --keepParent --norsrc --noextattr "$app" "$archive"
ditto -x -k "$archive" "$work_dir/check"
codesign --verify --deep --strict "$work_dir/check/$app_name"
cmp "$app/Contents/MacOS/WordBar" "$work_dir/check/$app_name/Contents/MacOS/WordBar"

if [[ -d "$dist_dir/$app_name" ]]; then
    mv "$dist_dir/$app_name" "$work_dir/previous.app"
fi
mv "$app" "$dist_dir/$app_name"
mv -f "$archive" "$dist_dir/$archive_name"
echo "应用：$dist_dir/$app_name"
echo "压缩包：$dist_dir/$archive_name"
