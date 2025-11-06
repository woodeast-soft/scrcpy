#!/system/bin/sh

# scrcpy推流脚本 (保持原有逻辑不变)
# 使用: start_stream.sh <scid> <sn> <node_host>

echo "start scrcpy streaming"

# 只杀掉推流进程，不影响截图进程
PID=$(ps -A | grep 'com.genymobile.scrcpy.stream' | awk '{print $2}')
if [ ! -z "$PID" ]; then
  echo "kill existing scrcpy streaming process: $PID"
  ps -A | grep 'com.genymobile.scrcpy.stream' | awk '{print $2}' | xargs kill -9
fi

# 启动推流进程，使用专用的nice-name
sh -c "CLASSPATH=/data/local/tmp/scrcpy-server /system/bin/nohup /system/bin/app_process /system/bin --nice-name=com.genymobile.scrcpy.stream com.genymobile.scrcpy.Server 3.3.1 scid=$1 sn=$2 audio=false control=false cleanup=false raw_stream=true max_size=1280 video_bit_rate=2097152 node_host=$3 > /data/local/tmp/scrcpy_stream_log.txt 2>&1 &"

echo "scrcpy streaming started with scid=$1, sn=$2, host=$3"
exit