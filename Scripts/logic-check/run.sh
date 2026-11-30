#!/bin/sh
# 逻辑层自检：把排序 / 筛选 / 格式化三个模块单独编译成命令行程序，跑断言。
# 不依赖 XCTest、不需要 Xcode 工程和签名，几秒钟出结果。
# 用法：sh Scripts/logic-check/run.sh

set -e

# 切到仓库根目录，保证下面的相对路径怎么调都能跑
cd "$(dirname "$0")/../.."

BUILD_DIR="${TMPDIR:-/tmp}/mediapicker-logic-check"
OUTPUT="$BUILD_DIR/logic-check"
LOG="$BUILD_DIR/build.log"
mkdir -p "$BUILD_DIR"

# 先清掉旧产物，否则编译失败时会被上一次的结果蒙混过去
rm -f "$OUTPUT"

echo "编译逻辑层..."
set +e
swiftc -O \
    -o "$OUTPUT" \
    Sources/Model/PWMediaSort.swift \
    Sources/Model/PWMediaFilter.swift \
    Sources/Model/PWMediaItem.swift \
    Sources/Model/PWSelectionStore.swift \
    Sources/Support/PWMediaFormatters.swift \
    Sources/Support/PWGridMath.swift \
    Sources/Preview/PWPreviewMath.swift \
    Scripts/logic-check/main.swift \
    -framework Photos \
    > "$LOG" 2>&1
STATUS=$?
set -e

# macOS 上没有 CoreAudioTypes 框架，链接器会提一条无关警告，过滤掉免得吓人
grep -v "CoreAudioTypes" "$LOG" || true

if [ $STATUS -ne 0 ] || [ ! -f "$OUTPUT" ]; then
    echo ""
    echo "编译失败，退出码 $STATUS"
    exit 1
fi

echo ""
"$OUTPUT"
