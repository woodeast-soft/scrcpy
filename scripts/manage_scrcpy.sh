#!/system/bin/sh

# scrcpy进程管理脚本
# 使用: manage_scrcpy.sh <command> [args...]

COMMAND=$1

case $COMMAND in
    "start_stream")
        # 启动推流: manage_scrcpy.sh start_stream <scid> <sn> <node_host>
        /system/bin/sh /data/local/tmp/start_stream.sh $2 $3 $4
        ;;
        
    "stop_stream")
        # 停止推流
        echo "stopping scrcpy streaming"
        PID=$(ps -A | grep 'com.genymobile.scrcpy.stream' | awk '{print $2}')
        if [ ! -z "$PID" ]; then
            echo "killing streaming process: $PID"
            ps -A | grep 'com.genymobile.scrcpy.stream' | awk '{print $2}' | xargs kill -9
            echo "streaming stopped"
        else
            echo "no streaming process found"
        fi
        ;;
        
    "screenshot")
        # 截图: manage_scrcpy.sh screenshot [max_size] [bit_rate] [quality]
        /system/bin/sh /data/local/tmp/take_screenshot.sh $2 $3 $4
        ;;
        
    "status")
        # 查看进程状态
        echo "=== scrcpy Process Status ==="
        
        STREAM_PID=$(ps -A | grep 'com.genymobile.scrcpy.stream' | awk '{print $2}')
        if [ ! -z "$STREAM_PID" ]; then
            echo "Streaming process: RUNNING (PID: $STREAM_PID)"
        else
            echo "Streaming process: STOPPED"
        fi
        
        SCREENSHOT_PID=$(ps -A | grep 'com.genymobile.scrcpy.screenshot' | awk '{print $2}')
        if [ ! -z "$SCREENSHOT_PID" ]; then
            echo "Screenshot process: RUNNING (PID: $SCREENSHOT_PID)"
        else
            echo "Screenshot process: STOPPED"
        fi
        
        echo "=========================="
        ;;
        
    "cleanup")
        # 清理所有scrcpy进程
        echo "cleaning up all scrcpy processes"
        
        # 清理推流进程
        STREAM_PIDS=$(ps -A | grep 'com.genymobile.scrcpy.stream' | awk '{print $2}')
        if [ ! -z "$STREAM_PIDS" ]; then
            echo "killing streaming processes: $STREAM_PIDS"
            echo "$STREAM_PIDS" | xargs kill -9
        fi
        
        # 清理截图进程
        SCREENSHOT_PIDS=$(ps -A | grep 'com.genymobile.scrcpy.screenshot' | awk '{print $2}')
        if [ ! -z "$SCREENSHOT_PIDS" ]; then
            echo "killing screenshot processes: $SCREENSHOT_PIDS"
            echo "$SCREENSHOT_PIDS" | xargs kill -9
        fi
        
        # 清理任何残留的scrcpy进程
        OTHER_PIDS=$(ps -A | grep 'com.genymobile.scrcpy' | grep -v '.stream' | grep -v '.screenshot' | awk '{print $2}')
        if [ ! -z "$OTHER_PIDS" ]; then
            echo "killing other scrcpy processes: $OTHER_PIDS"
            echo "$OTHER_PIDS" | xargs kill -9
        fi
        
        echo "cleanup completed"
        ;;
        
    "test")
        # 测试截图功能
        echo "testing screenshot functionality..."
        RESULT=$(/system/bin/sh /data/local/tmp/take_screenshot.sh 1920 8000000 90)
        
        if echo "$RESULT" | grep -q "SCREENSHOT_BASE64:"; then
            BASE64_DATA=$(echo "$RESULT" | sed 's/SCREENSHOT_BASE64://')
            DATA_LENGTH=$(echo -n "$BASE64_DATA" | wc -c)
            echo "Screenshot test SUCCESS - captured $DATA_LENGTH bytes of base64 data"
            echo "First 100 characters: $(echo "$BASE64_DATA" | head -c 100)..."
        elif echo "$RESULT" | grep -q "SCREENSHOT_ERROR:"; then
            ERROR_MSG=$(echo "$RESULT" | sed 's/SCREENSHOT_ERROR://')
            echo "Screenshot test FAILED - Error: $ERROR_MSG"
        else
            echo "Screenshot test FAILED - Unexpected output: $RESULT"
        fi
        ;;
        
    *)
        echo "Usage: manage_scrcpy.sh <command> [args...]"
        echo ""
        echo "Commands:"
        echo "  start_stream <scid> <sn> <node_host>  - Start streaming process"
        echo "  stop_stream                           - Stop streaming process"
        echo "  screenshot [max_size] [bit_rate]      - Take a screenshot"
        echo "  status                               - Show process status"
        echo "  cleanup                              - Kill all scrcpy processes"
        echo "  test                                 - Test screenshot functionality"
        echo ""
        echo "Examples:"
        echo "  manage_scrcpy.sh start_stream 12345 device001 192.168.1.100:8080"
        echo "  manage_scrcpy.sh screenshot 1920 8000000"
        echo "  manage_scrcpy.sh status"
        ;;
esac

exit