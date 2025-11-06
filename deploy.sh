#!/bin/bash

# scrcpy双进程架构部署脚本
# 用于将改造后的scrcpy和相关脚本部署到Android设备

set -e

DEVICE_SERIAL=""
FORCE_DEPLOY=false

# 解析命令行参数
while [[ $# -gt 0 ]]; do
    case $1 in
        -s|--serial)
            DEVICE_SERIAL="$2"
            shift 2
            ;;
        -f|--force)
            FORCE_DEPLOY=true
            shift
            ;;
        -h|--help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  -s, --serial SERIAL    Specify device serial number"
            echo "  -f, --force           Force redeploy all files"
            echo "  -h, --help            Show this help message"
            echo ""
            echo "Examples:"
            echo "  $0                    Deploy to the only connected device"
            echo "  $0 -s emulator-5554   Deploy to specific device"
            echo "  $0 -f                 Force redeploy all files"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# 构建adb命令前缀
if [ -n "$DEVICE_SERIAL" ]; then
    ADB_CMD="adb -s $DEVICE_SERIAL"
    echo "Using device: $DEVICE_SERIAL"
else
    ADB_CMD="adb"
    echo "Using default device"
fi

# 检查设备连接
echo "Checking device connection..."
if ! $ADB_CMD shell echo "Device connected" > /dev/null 2>&1; then
    echo "Error: No device connected or device not responding"
    exit 1
fi

DEVICE_INFO=$($ADB_CMD shell getprop ro.build.version.release 2>/dev/null || echo "Unknown")
echo "Android version: $DEVICE_INFO"

# 定义文件列表
FILES_TO_DEPLOY=(
    "server/build/outputs/apk/debug/scrcpy-server.jar:/data/local/tmp/scrcpy-server"
    "scripts/start_stream.sh:/data/local/tmp/start_stream.sh"
    "scripts/take_screenshot.sh:/data/local/tmp/take_screenshot.sh"
    "scripts/manage_scrcpy.sh:/data/local/tmp/manage_scrcpy.sh"
)

echo ""
echo "=== Deploying scrcpy Dual-Process Architecture ==="

# 检查并创建必要的目录
echo "Creating directories..."
$ADB_CMD shell "mkdir -p /data/local/tmp" 2>/dev/null || true

# 部署文件
for file_mapping in "${FILES_TO_DEPLOY[@]}"; do
    local_file=$(echo $file_mapping | cut -d: -f1)
    remote_file=$(echo $file_mapping | cut -d: -f2)
    
    echo "Deploying: $local_file -> $remote_file"
    
    # 检查本地文件是否存在
    if [ ! -f "$local_file" ]; then
        echo "Warning: Local file not found: $local_file"
        echo "Please make sure to build the project first"
        continue
    fi
    
    # 检查是否需要更新
    if [ "$FORCE_DEPLOY" = false ]; then
        if $ADB_CMD shell "[ -f '$remote_file' ]" 2>/dev/null; then
            LOCAL_SIZE=$(stat -f%z "$local_file" 2>/dev/null || stat -c%s "$local_file" 2>/dev/null || echo "0")
            REMOTE_SIZE=$($ADB_CMD shell "stat -c%s '$remote_file'" 2>/dev/null || echo "0")
            
            if [ "$LOCAL_SIZE" = "$REMOTE_SIZE" ]; then
                echo "  -> Skipping (same size), use -f to force update"
                continue
            fi
        fi
    fi
    
    # 推送文件
    if $ADB_CMD push "$local_file" "$remote_file" > /dev/null 2>&1; then
        echo "  -> Success"
    else
        echo "  -> Failed to push $local_file"
        exit 1
    fi
done

# 设置脚本执行权限
echo ""
echo "Setting script permissions..."
$ADB_CMD shell "chmod 755 /data/local/tmp/start_stream.sh"
$ADB_CMD shell "chmod 755 /data/local/tmp/take_screenshot.sh"
$ADB_CMD shell "chmod 755 /data/local/tmp/manage_scrcpy.sh"
echo "Permissions set successfully"

# 清理现有进程（如果存在）
echo ""
echo "Cleaning up existing processes..."
$ADB_CMD shell "/data/local/tmp/manage_scrcpy.sh cleanup" 2>/dev/null || true

# 测试截图功能
echo ""
echo "Testing screenshot functionality..."
TEST_RESULT=$($ADB_CMD shell "/data/local/tmp/manage_scrcpy.sh test" 2>&1)

if echo "$TEST_RESULT" | grep -q "SUCCESS"; then
    echo "✅ Screenshot test PASSED"
    echo "$TEST_RESULT" | grep "SUCCESS"
else
    echo "❌ Screenshot test FAILED"
    echo "$TEST_RESULT"
    echo ""
    echo "Check logs with: adb shell cat /data/local/tmp/scrcpy_screenshot_log.txt"
fi

echo ""
echo "=== Deployment Summary ==="
echo "✅ Files deployed successfully"
echo "✅ Scripts permissions set"
echo "✅ Cleanup completed"

if echo "$TEST_RESULT" | grep -q "SUCCESS"; then
    echo "✅ Screenshot functionality verified"
else
    echo "⚠️  Screenshot functionality needs checking"
fi

echo ""
echo "=== Usage Examples ==="
echo ""
echo "1. Start streaming (替代原有脚本):"
echo "   adb shell \"/data/local/tmp/manage_scrcpy.sh start_stream 12345 device001 192.168.1.100:8080\""
echo ""
echo "2. Take screenshot (替代minicap):"
echo "   adb shell \"/data/local/tmp/manage_scrcpy.sh screenshot 1920 8000000\""
echo ""
echo "3. Check process status:"
echo "   adb shell \"/data/local/tmp/manage_scrcpy.sh status\""
echo ""
echo "4. Stop streaming:"
echo "   adb shell \"/data/local/tmp/manage_scrcpy.sh stop_stream\""
echo ""
echo "5. Cleanup all processes:"
echo "   adb shell \"/data/local/tmp/manage_scrcpy.sh cleanup\""

echo ""
echo "=== Integration with AW Process ==="
echo "In your AW process, replace minicap calls with:"
echo "String result = Runtime.getRuntime().exec(\"/data/local/tmp/take_screenshot.sh 1920 8000000 90\");"
echo "// Parse result for SCREENSHOT_BASE64: or SCREENSHOT_ERROR:"

echo ""
echo "🎉 Deployment completed successfully!"
echo "   Log files: /data/local/tmp/scrcpy_*_log.txt"