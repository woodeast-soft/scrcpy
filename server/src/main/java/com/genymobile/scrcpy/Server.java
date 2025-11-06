package com.genymobile.scrcpy;

import com.genymobile.scrcpy.audio.AudioCapture;
import com.genymobile.scrcpy.audio.AudioCodec;
import com.genymobile.scrcpy.audio.AudioDirectCapture;
import com.genymobile.scrcpy.audio.AudioEncoder;
import com.genymobile.scrcpy.audio.AudioPlaybackCapture;
import com.genymobile.scrcpy.audio.AudioRawRecorder;
import com.genymobile.scrcpy.audio.AudioSource;
import com.genymobile.scrcpy.control.ControlChannel;
import com.genymobile.scrcpy.control.Controller;
import com.genymobile.scrcpy.device.ConfigurationException;
import com.genymobile.scrcpy.device.DesktopConnection;
import com.genymobile.scrcpy.device.Device;
import com.genymobile.scrcpy.device.NewDisplay;
import com.genymobile.scrcpy.device.Streamer;
import com.genymobile.scrcpy.opengl.OpenGLRunner;
import com.genymobile.scrcpy.util.Ln;
import com.genymobile.scrcpy.util.LogUtils;
import com.genymobile.scrcpy.video.CameraCapture;
import com.genymobile.scrcpy.video.NewDisplayCapture;
import com.genymobile.scrcpy.video.ScreenCapture;
import com.genymobile.scrcpy.video.SurfaceCapture;
import com.genymobile.scrcpy.video.SurfaceEncoder;
import com.genymobile.scrcpy.video.ScreenshotEncoder;
import com.genymobile.scrcpy.video.VideoSource;

import android.annotation.SuppressLint;
import android.os.Build;
import android.os.Looper;

import java.io.File;
import java.io.IOException;
import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.atomic.AtomicLong;

public final class Server {

    public static final String SERVER_PATH;

    static {
        String[] classPaths = System.getProperty("java.class.path").split(File.pathSeparator);
        // By convention, scrcpy is always executed with the absolute path of scrcpy-server.jar as the first item in the classpath
        SERVER_PATH = classPaths[0];
    }

    private static class Completion {
        private int running;
        private boolean fatalError;

        Completion(int running) {
            this.running = running;
        }

        synchronized void addCompleted(boolean fatalError) {
            --running;
            if (fatalError) {
                this.fatalError = true;
            }
            if (running == 0 || this.fatalError) {
                Looper.getMainLooper().quitSafely();
            }
        }
    }

    private Server() {
        // not instantiable
    }

    private static void scrcpy(Options options) throws IOException, ConfigurationException {
        if (Build.VERSION.SDK_INT < AndroidVersions.API_31_ANDROID_12 && options.getVideoSource() == VideoSource.CAMERA) {
            Ln.e("Camera mirroring is not supported before Android 12");
            throw new ConfigurationException("Camera mirroring is not supported");
        }

        if (Build.VERSION.SDK_INT < AndroidVersions.API_29_ANDROID_10) {
            if (options.getNewDisplay() != null) {
                Ln.e("New virtual display is not supported before Android 10");
                throw new ConfigurationException("New virtual display is not supported");
            }
            if (options.getDisplayImePolicy() != -1) {
                Ln.e("Display IME policy is not supported before Android 10");
                throw new ConfigurationException("Display IME policy is not supported");
            }
        }

        // 检查是否为截图模式 - 完全独立的处理逻辑
        boolean screenshotMode = options.getScreenshotMode();
        if (screenshotMode) {
            handleScreenshotMode(options);
            return; // 截图完成后直接退出进程
        }

        // 原有的推流模式逻辑保持不变
        CleanUp cleanUp = null;

        if (options.getCleanup()) {
            cleanUp = CleanUp.start(options);
        }

        int scid = options.getScid();
        boolean tunnelForward = options.isTunnelForward();
        boolean control = options.getControl();
        boolean video = options.getVideo();
        boolean audio = options.getAudio();
        boolean sendDummyByte = options.getSendDummyByte();

        Workarounds.apply();

        List<AsyncProcessor> asyncProcessors = new ArrayList<>();

//        DesktopConnection connection = DesktopConnection.open(scid, tunnelForward, video, audio, control, sendDummyByte);
        try {
//            if (options.getSendDeviceMeta()) {
//                connection.sendDeviceMeta(Device.getDeviceName());
//            }

            Controller controller = null;

//            if (control) {
//                ControlChannel controlChannel = connection.getControlChannel();
//                controller = new Controller(controlChannel, cleanUp, options);
//                asyncProcessors.add(controller);
//            }

//            if (audio) {
//                AudioCodec audioCodec = options.getAudioCodec();
//                AudioSource audioSource = options.getAudioSource();
//                AudioCapture audioCapture;
//                if (audioSource.isDirect()) {
//                    audioCapture = new AudioDirectCapture(audioSource);
//                } else {
//                    audioCapture = new AudioPlaybackCapture(options.getAudioDup());
//                }
//
//                Streamer audioStreamer = new Streamer(connection.getAudioFd(), audioCodec, options.getSendCodecMeta(), options.getSendFrameMeta());
//                AsyncProcessor audioRecorder;
//                if (audioCodec == AudioCodec.RAW) {
//                    audioRecorder = new AudioRawRecorder(audioCapture, audioStreamer);
//                } else {
//                    audioRecorder = new AudioEncoder(audioCapture, audioStreamer, options);
//                }
//                asyncProcessors.add(audioRecorder);
//            }

            if (video) {
                String wsEndpoint = options.getWsEndpoint();
                String sn = options.getSn();
                
                // Normal video streaming mode
                Streamer videoStreamer = new Streamer(null, options.getVideoCodec(), options.getSendCodecMeta(),
                        options.getSendFrameMeta());

                Streamer.initWebSocket(wsEndpoint, scid, sn);
                SurfaceCapture surfaceCapture;
                if (options.getVideoSource() == VideoSource.DISPLAY) {
                    NewDisplay newDisplay = options.getNewDisplay();
                    if (newDisplay != null) {
                        surfaceCapture = new NewDisplayCapture(controller, options);
                    } else {
                        assert options.getDisplayId() != Device.DISPLAY_ID_NONE;
                        surfaceCapture = new ScreenCapture(controller, options);
                    }
                } else {
                    surfaceCapture = new CameraCapture(options);
                }
                SurfaceEncoder surfaceEncoder = new SurfaceEncoder(surfaceCapture, videoStreamer, options);

                surfaceEncoder.pause(); // Start paused

//                AtomicLong lastTickTime = new AtomicLong();
//                AtomicLong lastBig = new AtomicLong();

                Streamer.messageListener = message -> {
                    String[] args = message.split("\\|");
                    switch (args[0]) {
//                        case "set": {
//                            if (args.length >= 4) {
//                                surfaceEncoder.resume();
//                                surfaceEncoder.requestReset();
//                            }
//                            if (args.length >= 4 && Integer.parseInt(args[3]) >= 1280) {
//                                lastBig.set(System.currentTimeMillis());
//                            }
//                            lastTickTime.set(System.currentTimeMillis());
//                            break;
//                        }
                        case "request": {
//                            lastTickTime.set(System.currentTimeMillis());
                            surfaceEncoder.resume();
                            surfaceEncoder.requestReset();
                            break;
                        }
                    }
                    Ln.i("WebSocket message: " + message);
                };

                Ln.i("WebSocket message listener configured and encoder initially paused");

                asyncProcessors.add(surfaceEncoder);

                if (controller != null) {
                    controller.setSurfaceCapture(surfaceCapture);
                }
            }

            Completion completion = new Completion(asyncProcessors.size());
            for (AsyncProcessor asyncProcessor : asyncProcessors) {
                asyncProcessor.start((fatalError) -> {
                    completion.addCompleted(fatalError);
                });
            }

            Looper.loop(); // interrupted by the Completion implementation
        } finally {
            if (cleanUp != null) {
                cleanUp.interrupt();
            }
            for (AsyncProcessor asyncProcessor : asyncProcessors) {
                asyncProcessor.stop();
            }

            OpenGLRunner.quit(); // quit the OpenGL thread, if any

//            connection.shutdown();

            try {
                if (cleanUp != null) {
                    cleanUp.join();
                }
                for (AsyncProcessor asyncProcessor : asyncProcessors) {
                    asyncProcessor.join();
                }
                OpenGLRunner.join();
            } catch (InterruptedException e) {
                // ignore
            }

//            connection.close();
        }
    }

    /**
     * 处理截图模式 - 完全独立的进程逻辑
     * 直接输出纯base64数据，供AndroidSwarm读取
     */
    private static void handleScreenshotMode(Options options) {
        try {
            Ln.i("Starting screenshot mode");
            
            // 创建截图专用的SurfaceCapture
            SurfaceCapture surfaceCapture;
            if (options.getVideoSource() == VideoSource.DISPLAY) {
                NewDisplay newDisplay = options.getNewDisplay();
                if (newDisplay != null) {
                    surfaceCapture = new NewDisplayCapture(null, options);
                } else {
                    assert options.getDisplayId() != Device.DISPLAY_ID_NONE;
                    surfaceCapture = new ScreenCapture(null, options);
                }
            } else {
                surfaceCapture = new CameraCapture(options);
            }
            
            // 创建截图专用的编码器
            Streamer screenshotStreamer = new Streamer(null, options.getVideoCodec(), false, false);
            ScreenshotEncoder screenshotEncoder = new ScreenshotEncoder(surfaceCapture, screenshotStreamer, options);
            
            // 执行截图
            String base64Screenshot = screenshotEncoder.takeScreenshot();
            
            if (base64Screenshot != null && !base64Screenshot.isEmpty()) {
                // 直接输出纯base64数据到标准输出，无前缀，供AndroidSwarm直接读取
                System.out.println(base64Screenshot);
                System.out.flush();
                
                // 日志输出到stderr，不影响stdout的纯净性
                System.err.println("Screenshot captured: " + base64Screenshot.length() + " chars");
                System.err.flush();
            } else {
                // 错误信息输出到stderr
                System.err.println("Failed to capture screenshot");
                System.err.flush();
                // 返回非零退出码表示失败
                System.exit(1);
            }
            
        } catch (Exception e) {
            // 错误信息输出到stderr
            System.err.println("Screenshot error: " + e.getMessage());
            System.err.flush();
            // 返回非零退出码表示失败
            System.exit(1);
        }
    }


    private static void prepareMainLooper() {
        // Like Looper.prepareMainLooper(), but with quitAllowed set to true
        Looper.prepare();
        synchronized (Looper.class) {
            try {
                @SuppressLint("DiscouragedPrivateApi")
                Field field = Looper.class.getDeclaredField("sMainLooper");
                field.setAccessible(true);
                field.set(null, Looper.myLooper());
            } catch (ReflectiveOperationException e) {
                throw new AssertionError(e);
            }
        }
    }

    public static void main(String... args) {
        int status = 0;
        try {
            internalMain(args);
        } catch (Throwable t) {
            Ln.e(t.getMessage(), t);
            status = 1;
        } finally {
            // By default, the Java process exits when all non-daemon threads are terminated.
            // The Android SDK might start some non-daemon threads internally, preventing the scrcpy server to exit.
            // So force the process to exit explicitly.
            System.exit(status);
        }
    }

    private static void internalMain(String... args) throws Exception {
        Thread.setDefaultUncaughtExceptionHandler((t, e) -> {
            Ln.e("Exception on thread " + t, e);
        });

        prepareMainLooper();

        // Parse options first to know if we are in screenshot mode before printing anything
        Options options = Options.parse(args);
        boolean screenshotMode = options.getScreenshotMode();

        // In screenshot mode, avoid any logs to stdout and do not disable system streams,
        // so that handleScreenshotMode() can print pure base64 to stdout.
        if (!screenshotMode) {
            Ln.i("Input arguments: " + Arrays.toString(args));
            String wsEndpoint = options.getWsEndpoint();
            if (wsEndpoint != null && !wsEndpoint.isEmpty()) {
                Ln.i("WebSocket endpoint: " + wsEndpoint);
            }
            Ln.disableSystemStreams();
        }

        if (screenshotMode) {
            // Suppress INFO/DEBUG logs that go to stdout; only allow ERROR (to stderr)
            Ln.initLogLevel(Ln.Level.ERROR);
        } else {
            Ln.initLogLevel(options.getLogLevel());
            Ln.i("Device: [" + Build.MANUFACTURER + "] " + Build.BRAND + " " + Build.MODEL + " (Android " + Build.VERSION.RELEASE + ")");
        }

        if (options.getList()) {
            if (options.getCleanup()) {
                CleanUp.unlinkSelf();
            }

            if (options.getListEncoders()) {
                Ln.i(LogUtils.buildVideoEncoderListMessage());
                Ln.i(LogUtils.buildAudioEncoderListMessage());
            }
            if (options.getListDisplays()) {
                Ln.i(LogUtils.buildDisplayListMessage());
            }
            if (options.getListCameras() || options.getListCameraSizes()) {
                Workarounds.apply();
                Ln.i(LogUtils.buildCameraListMessage(options.getListCameraSizes()));
            }
            if (options.getListApps()) {
                Workarounds.apply();
                Ln.i("Processing Android apps... (this may take some time)");
                Ln.i(LogUtils.buildAppListMessage());
            }
            // Just print the requested data, do not mirror
            return;
        }

        try {
            scrcpy(options);
        } catch (ConfigurationException e) {
            // Do not print stack trace, a user-friendly error-message has already been logged
        }
    }
}
