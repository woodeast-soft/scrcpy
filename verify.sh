#!/bin/bash

# 快速验证脚本 - 验证双进程架构是否正常工作
# Quick verification script for dual-process architecture

set -e

DEVICE_SERIAL=""
TEST_SCID="12345"
TEST_SN="test_device"
TEST_HOST="192.168.1.100:8080"

# 解析参数
while [[ $# -gt 0 ]]; do
    case $1 in
        -s|--serial)
            DEVICE_SERIAL="$2"
            shift 2
            ;;
        *)
            echo "Usage: $0 [-s device_serial]"
            exit 1
            ;;
    esac
done

# 构建adb命令
if [ -n "$DEVICE_SERIAL" ]; then
    ADB_CMD="adb -s $DEVICE_SERIAL"
else
    ADB_CMD="adb"
fi

echo "🚀 scrcpy双进程架构快速验证"
echo "================================"

# 检查设备连接
echo "1. 检查设备连接..."
if ! $ADB_CMD shell echo "connected" > /dev/null 2>&1; then
    echo "❌ 设备未连接或无响应"
    exit 1
fi
echo "✅ 设备连接正常"

# 检查文件部署
echo ""
echo "2. 检查文件部署..."
MISSING_FILES=""

if ! $ADB_CMD shell "[ -f /data/local/tmp/scrcpy-server ]"; then
    MISSING_FILES="$MISSING_FILES scrcpy-server"
fi

if ! $ADB_CMD shell "[ -f /data/local/tmp/manage_scrcpy.sh ]"; then
    MISSING_FILES="$MISSING_FILES manage_scrcpy.sh"
fi

if ! $ADB_CMD shell "[ -f /data/local/tmp/take_screenshot.sh ]"; then
    MISSING_FILES="$MISSING_FILES take_screenshot.sh"
fi

if [ -n "$MISSING_FILES" ]; then
    echo "❌ 缺少文件: $MISSING_FILES"
    echo "请运行: ./deploy.sh"
    exit 1
fi
echo "✅ 所有文件已部署"

# 清理现有进程
echo ""
echo "3. 清理现有进程..."
$ADB_CMD shell "/data/local/tmp/manage_scrcpy.sh cleanup" > /dev/null 2>&1
echo "✅ 进程清理完成"

# 测试截图功能
echo ""
echo "4. 测试截图功能..."
echo "   正在截图，请稍等..."

SCREENSHOT_START=$(date +%s%3N)
SCREENSHOT_RESULT=$($ADB_CMD shell "/data/local/tmp/manage_scrcpy.sh screenshot 1280 4000000 80" 2>/dev/null)
SCREENSHOT_END=$(date +%s%3N)
SCREENSHOT_TIME=$((SCREENSHOT_END - SCREENSHOT_START))

if echo "$SCREENSHOT_RESULT" | grep -q "SCREENSHOT_BASE64:"; then
    BASE64_DATA=$(echo "$SCREENSHOT_RESULT" | grep "SCREENSHOT_BASE64:" | sed 's/SCREENSHOT_BASE64://')
    DATA_SIZE=$(echo -n "$BASE64_DATA" | wc -c)
    echo "✅ 截图功能正常"
    echo "   耗时: ${SCREENSHOT_TIME}ms"
    echo "   数据大小: ${DATA_SIZE} 字符"
    echo "   预览: ${BASE64_DATA:0:50}..."
else
    echo "❌ 截图功能异常"
    echo "   输出: $SCREENSHOT_RESULT"
    echo "   请检查日志: adb shell cat /data/local/tmp/scrcpy_screenshot_log.txt"
fi

# 测试进程管理
echo ""
echo "5. 测试进程管理..."

# 启动推流进程(但不真正连接WebSocket，只是测试进程启动)
echo "   启动推流进程..."
$ADB_CMD shell "/data/local/tmp/start_stream.sh $TEST_SCID $TEST_SN fake_host:8080" > /dev/null 2>&1
sleep 2

# 检查进程状态
PROCESS_STATUS=$($ADB_CMD shell "/data/local/tmp/manage_scrcpy.sh status" 2>/dev/null)

if echo "$PROCESS_STATUS" | grep -q "Streaming process: RUNNING"; then
    echo "✅ 推流进程启动正常"
    
    # 在推流进程运行时测试截图
    echo "   测试推流+截图并行..."
    PARALLEL_RESULT=$($ADB_CMD shell "/data/local/tmp/take_screenshot.sh 1280 4000000 80" 2>/dev/null)
    
    if echo "$PARALLEL_RESULT" | grep -q "SCREENSHOT_BASE64:"; then
        echo "✅ 推流+截图并行正常"
    else
        echo "⚠️  推流+截图并行可能有问题"
    fi
    
    # 停止推流进程
    echo "   停止推流进程..."
    $ADB_CMD shell "/data/local/tmp/manage_scrcpy.sh stop_stream" > /dev/null 2>&1
    
else
    echo "⚠️  推流进程启动可能有问题"
fi

# 性能基准测试
echo ""
echo "6. 性能基准测试..."
echo "   执行3次截图测试..."

TOTAL_TIME=0
SUCCESS_COUNT=0

for i in {1..3}; do
    START_TIME=$(date +%s%3N)
    TEST_RESULT=$($ADB_CMD shell "/data/local/tmp/take_screenshot.sh 1920 8000000 90" 2>/dev/null)
    END_TIME=$(date +%s%3N)
    DURATION=$((END_TIME - START_TIME))
    
    if echo "$TEST_RESULT" | grep -q "SCREENSHOT_BASE64:"; then
        SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
        TOTAL_TIME=$((TOTAL_TIME + DURATION))
        echo "   测试 $i: ✅ ${DURATION}ms"
    else
        echo "   测试 $i: ❌ 失败"
    fi
done

if [ $SUCCESS_COUNT -gt 0 ]; then
    AVG_TIME=$((TOTAL_TIME / SUCCESS_COUNT))
    echo "✅ 性能测试完成"
    echo "   成功率: $SUCCESS_COUNT/3"
    echo "   平均耗时: ${AVG_TIME}ms"
    echo "   vs minicap: 预计快3倍+"
else
    echo "❌ 性能测试失败"
fi

# 最终清理
echo ""
echo "7. 清理测试环境..."
$ADB_CMD shell "/data/local/tmp/manage_scrcpy.sh cleanup" > /dev/null 2>&1
echo "✅ 清理完成"

echo ""
echo "🎉 验证完成！"
echo "================================"

# 总结报告
echo "📊 测试总结:"

if echo "$SCREENSHOT_RESULT" | grep -q "SCREENSHOT_BASE64:"; then
    echo "✅ 截图功能: 正常 (${SCREENSHOT_TIME}ms)"
else
    echo "❌ 截图功能: 异常"
fi

if echo "$PROCESS_STATUS" | grep -q "RUNNING"; then
    echo "✅ 进程管理: 正常"
else
    echo "⚠️  进程管理: 需要检查"
fi

if [ $SUCCESS_COUNT -gt 0 ]; then
    echo "✅ 性能表现: 平均${AVG_TIME}ms"
else
    echo "❌ 性能表现: 需要调试"
fi

echo ""
echo "📝 使用建议:"
echo "• 推流: adb shell \"/data/local/tmp/manage_scrcpy.sh start_stream <scid> <sn> <host>\""
echo "• 截图: adb shell \"/data/local/tmp/manage_scrcpy.sh screenshot [size] [bitrate]\""
echo "• 状态: adb shell \"/data/local/tmp/manage_scrcpy.sh status\""
echo "• 清理: adb shell \"/data/local/tmp/manage_scrcpy.sh cleanup\""

echo ""
echo "🔗 集成到aw进程:"
echo "String result = Runtime.getRuntime().exec(\"/data/local/tmp/take_screenshot.sh 1920 8000000 90\");"

if echo "$SCREENSHOT_RESULT" | grep -q "SCREENSHOT_BASE64:" && [ $SUCCESS_COUNT -gt 0 ]; then
    echo ""
    echo "🎊 恭喜！双进程架构部署成功，可以替代minicap使用了！"
    exit 0
else
    echo ""
    echo "⚠️  部分功能异常，请检查日志并重新部署"
    exit 1
fi