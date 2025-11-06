#!/system/bin/sh

# scrcpy截图脚本 - 替代minicap
# 使用: take_screenshot.sh [max_size] [video_bit_rate] [quality] [output_path]
# 说明:
#   - 无 output_path: 打印 "SCREENSHOT_BASE64:<base64>"
#   - 有 output_path 且存在 base64 命令: 将图片写入文件，并仍打印前缀形式
# 输出: SCREENSHOT_BASE64:base64data 或 SCREENSHOT_ERROR:error_message

MAX_SIZE=${1:-1920}
VIDEO_BIT_RATE=${2:-8000000}
QUALITY=${3:-90}
OUTPUT_PATH="$4"

echo "taking screenshot with scrcpy, max_size=$MAX_SIZE, bit_rate=$VIDEO_BIT_RATE" >&2

# 启动截图进程，使用专用的nice-name，不与推流进程冲突
# 注意：Server 截图模式会将纯 base64 数据输出到 stdout，错误输出到 stderr 并返回非零退出码
LOG_FILE=/data/local/tmp/scrcpy_screenshot_log.txt
CMD="CLASSPATH=/data/local/tmp/scrcpy-server /system/bin/app_process /system/bin --nice-name=com.genymobile.scrcpy.screenshot com.genymobile.scrcpy.Server 3.3.1 screenshot_mode=true audio=false control=false cleanup=false raw_stream=true max_size=$MAX_SIZE video_bit_rate=$VIDEO_BIT_RATE log_level=error"

# 捕获 stdout 作为 base64，stderr 重定向到日志文件
RAW_OUTPUT=$(sh -c "$CMD" 2>"$LOG_FILE")
# 兼容旧版本server：过滤任何以"[server] "开头的日志行，仅保留纯base64
BASE64_DATA=$(echo "$RAW_OUTPUT" | sed -n '/^\[server\] /!p')
STATUS=$?

if [ $STATUS -eq 0 ] && [ -n "$BASE64_DATA" ]; then
    # 可选：写入输出文件（若提供并且设备支持 base64 命令）
    if [ -n "$OUTPUT_PATH" ]; then
        if command -v base64 >/dev/null 2>&1; then
            echo "$BASE64_DATA" | base64 -d > "$OUTPUT_PATH" 2>>"$LOG_FILE"
            if [ $? -ne 0 ]; then
                echo "SCREENSHOT_ERROR:failed to write decoded image to $OUTPUT_PATH" && exit 1
            fi
            echo "Wrote screenshot to $OUTPUT_PATH" >&2
        else
            echo "base64 binary not found, skip writing file" >&2
        fi
    fi
    echo "SCREENSHOT_BASE64:$BASE64_DATA"
    exit 0
else
    # 提取最后一行错误作为提示
    if [ -f "$LOG_FILE" ]; then
        LAST_ERR=$(tail -n 1 "$LOG_FILE")
    else
        LAST_ERR="unknown error"
    fi
    echo "SCREENSHOT_ERROR:${LAST_ERR}"
    exit 1
fi