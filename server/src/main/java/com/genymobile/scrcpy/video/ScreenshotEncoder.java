package com.genymobile.scrcpy.video;

import com.genymobile.scrcpy.AsyncProcessor;
import com.genymobile.scrcpy.Options;
import com.genymobile.scrcpy.device.ConfigurationException;
import com.genymobile.scrcpy.device.Size;
import com.genymobile.scrcpy.device.Streamer;
import com.genymobile.scrcpy.util.Ln;

import android.graphics.Bitmap;
import android.graphics.PixelFormat;
import android.graphics.ImageFormat;
import android.media.Image;
import android.media.ImageReader;
import android.os.Looper;
import android.util.Base64;
import android.util.Base64OutputStream;
import android.view.Surface;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.concurrent.TimeUnit;

/**
 * Single frame screenshot encoder based on scrcpy SurfaceEncoder
 */
public class ScreenshotEncoder implements AsyncProcessor {

    private final SurfaceCapture capture;
    private final Streamer streamer;

    private Thread thread;
    private String base64Screenshot = null;

    public ScreenshotEncoder(SurfaceCapture capture, Streamer streamer, Options options) {
        this.capture = capture;
        this.streamer = streamer;
    }

    public String takeScreenshot() throws IOException, ConfigurationException {
        base64Screenshot = null;
        capture.init(new CaptureReset());

        try {
            capture.prepare();
            Size size = capture.getSize();

            // Producer provides RGBA_8888 (error showed 0x1), so request RGBA_8888 to avoid format mismatch
            ImageReader imageReader = ImageReader.newInstance(size.getWidth(), size.getHeight(), PixelFormat.RGBA_8888, 2);
            Surface surface = imageReader.getSurface();

            boolean captureStarted = false;
            try {
                capture.start(surface);
                captureStarted = true;

                // Poll image for up to 3 seconds
                long deadlineNs = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
                Image image = null;
                while (image == null && System.nanoTime() < deadlineNs) {
                    image = imageReader.acquireLatestImage();
                    if (image == null) {
                        try {
                            Thread.sleep(10);
                        } catch (InterruptedException e) {
                            Thread.currentThread().interrupt();
                            break;
                        }
                    }
                }

                if (image == null) {
                    throw new IOException("Failed to capture screenshot within timeout");
                }

                try {
                    base64Screenshot = encodeImageToPngBase64(image);
                } finally {
                    image.close();
                }

            } finally {
                if (captureStarted) {
                    capture.stop();
                }
                imageReader.close();
            }
        } finally {
            capture.release();
        }

        return base64Screenshot;
    }

    private static String encodeImageToPngBase64(Image image) throws IOException {
        int width = image.getWidth();
        int height = image.getHeight();

        Image.Plane[] planes = image.getPlanes();
        int format = image.getFormat();

        Bitmap bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);

        if (format == PixelFormat.RGBA_8888) {
            // Single plane, pixelStride=4, rowStride>=width*4, order RGBA
            ByteBuffer buf = planes[0].getBuffer();
            int pixelStride = planes[0].getPixelStride(); // expected 4
            int rowStride = planes[0].getRowStride();
            int rowBytes = pixelStride * width;

            int[] out = new int[width * height];
            byte[] row = new byte[rowBytes];
            int offset = 0;
            for (int y = 0; y < height; y++) {
                buf.get(row, 0, rowBytes);
                for (int x = 0; x < width; x++) {
                    int i = x * pixelStride;
                    int r = row[i] & 0xFF;
                    int g = row[i + 1] & 0xFF;
                    int b = row[i + 2] & 0xFF;
                    // Force opaque alpha to avoid premultiplied-alpha darkening issues
                    out[offset + x] = 0xFF000000 | (r << 16) | (g << 8) | b;
                }
                offset += width;
                int padding = rowStride - rowBytes;
                if (padding > 0) {
                    buf.position(buf.position() + padding);
                }
            }
            bmp.setPixels(out, 0, width, 0, 0, width, height);
        } else if (format == ImageFormat.YUV_420_888) {
            // Convert YUV420 to ARGB
            if (planes == null || planes.length < 3) {
                throw new IOException("Unexpected plane count for YUV_420_888: " + (planes == null ? 0 : planes.length));
            }
            ByteBuffer yBuf = planes[0].getBuffer();
            ByteBuffer uBuf = planes[1].getBuffer();
            ByteBuffer vBuf = planes[2].getBuffer();

            int yRowStride = planes[0].getRowStride();
            int uRowStride = planes[1].getRowStride();
            int vRowStride = planes[2].getRowStride();
            int uPixelStride = planes[1].getPixelStride();
            int vPixelStride = planes[2].getPixelStride();

            int[] out = new int[width * height];
            for (int y = 0; y < height; y++) {
                int yRowStart = yRowStride * y;
                int uvRowStart = (y / 2) * uRowStride;
                int vvRowStart = (y / 2) * vRowStride;
                for (int x = 0; x < width; x++) {
                    int yIndex = yRowStart + x;
                    int uIndex = uvRowStart + (x / 2) * uPixelStride;
                    int vIndex = vvRowStart + (x / 2) * vPixelStride;

                    int Y = yBuf.get(yIndex) & 0xFF;
                    int U = uBuf.get(uIndex) & 0xFF;
                    int V = vBuf.get(vIndex) & 0xFF;

                    int C = Y - 16;
                    int D = U - 128;
                    int E = V - 128;
                    int R = clamp((298 * C + 409 * E + 128) >> 8);
                    int G = clamp((298 * C - 100 * D - 208 * E + 128) >> 8);
                    int B = clamp((298 * C + 516 * D + 128) >> 8);

                    out[y * width + x] = 0xFF000000 | (R << 16) | (G << 8) | B;
                }
            }
            bmp.setPixels(out, 0, width, 0, 0, width, height);
        } else {
            throw new IOException("Unsupported image format: 0x" + Integer.toHexString(format));
        }

        ByteArrayOutputStream baos = new ByteArrayOutputStream();
        Base64OutputStream b64 = new Base64OutputStream(baos, Base64.NO_WRAP);
        boolean ok = bmp.compress(Bitmap.CompressFormat.PNG, 100, b64);
        bmp.recycle();
        try {
            b64.close();
        } catch (IOException ignore) {}
        if (!ok) {
            throw new IOException("Failed to compress bitmap to PNG");
        }
        return new String(baos.toByteArray(), java.nio.charset.StandardCharsets.US_ASCII);
    }

    private static int clamp(int v) {
        if (v < 0) return 0;
        if (v > 255) return 255;
        return v;
    }

    // MediaCodec-based path removed for screenshot mode to ensure we output real image bytes

    @Override
    public void start(TerminationListener listener) {
        thread = new Thread(() -> {
            Looper.prepare();
            try {
                takeScreenshot();
                // Do not log INFO in screenshot mode, keep stdout clean
            } catch (Exception e) {
                Ln.e("Screenshot failed", e);
            } finally {
                listener.onTerminated(false);
            }
        }, "screenshot");
        thread.start();
    }

    @Override
    public void stop() {
        // Screenshot is a one-time operation, no need to stop
    }

    @Override
    public void join() throws InterruptedException {
        if (thread != null) {
            thread.join();
        }
    }

    public String getBase64Screenshot() {
        return base64Screenshot;
    }
}