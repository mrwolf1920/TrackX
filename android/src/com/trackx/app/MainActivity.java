package com.trackx.app;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Context;
import android.graphics.Rect;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.view.HapticFeedbackConstants;
import android.view.OrientationEventListener;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import java.util.Collections;
import java.io.BufferedReader;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.InputStreamReader;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.SecureRandom;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;
import org.json.JSONObject;

public class MainActivity extends Activity {
    private static final int DISCOVERY_PORT = 47651;
    private static final int UDP_CONTROL_PORT = 47652;
    private static final int TCP_PORT = 47653;

    private WebView webView;
    private WifiManager.MulticastLock multicastLock;
    private WifiManager.WifiLock wifiLock;
    private final ExecutorService bg = Executors.newCachedThreadPool();
    private final ExecutorService sendPool = Executors.newSingleThreadExecutor();
    private final AtomicBoolean running = new AtomicBoolean(true);
    private final AtomicBoolean connecting = new AtomicBoolean(false);
    private final AtomicBoolean connected = new AtomicBoolean(false);

    private volatile String mode = "wireless";
    private String phoneCode;
    private String phoneName;
    private String phoneId;

    private volatile int physicalRotation = 0;
    private OrientationEventListener orientationListener;
    private volatile Socket tcpSocket;
    private volatile DataOutputStream tcpOut;
    private volatile DatagramSocket udpSendSocket;
    private volatile InetAddress peerAddress;
    private volatile int peerUdpPort = UDP_CONTROL_PORT;
    private volatile TrackXCrypto crypto;

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        int codeNum = 1000 + new SecureRandom().nextInt(9000);
        phoneCode = String.valueOf(codeNum);
        phoneName = Build.MODEL != null ? Build.MODEL : "Android Phone";
        phoneId = "AND-" + phoneCode;

        WifiManager wm = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
        if (wm != null) {
            multicastLock = wm.createMulticastLock("trackx-discovery");
            multicastLock.setReferenceCounted(false);
            multicastLock.acquire();
            int lockMode = Build.VERSION.SDK_INT >= 29
                ? WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                : WifiManager.WIFI_MODE_FULL_HIGH_PERF;
            wifiLock = wm.createWifiLock(lockMode, "trackx-low-latency");
            wifiLock.setReferenceCounted(false);
            wifiLock.acquire();
        }

        webView = new WebView(this);
        WebSettings ws = webView.getSettings();
        ws.setJavaScriptEnabled(true);
        ws.setDomStorageEnabled(true);
        ws.setAllowFileAccess(true);
        ws.setAllowContentAccess(true);
        ws.setMediaPlaybackRequiresUserGesture(false);
        webView.setBackgroundColor(0xFF05070D);
        webView.setWebViewClient(new TrackXWebClient(this, phoneCode));
        webView.addJavascriptInterface(this, "TrackXNative");
        webView.loadUrl("file:///android_asset/web/index.html");
        setContentView(webView);
        applyGestureLock();
        try {
            startLockTask();
        } catch (Exception ignored) {
        }

        startDiscoveryListener();
        startUsbProbeLoop();
        startOrientationSensor();
    }

    private void startOrientationSensor() {
        orientationListener = new TrackXOrientationListener(this);
        if (orientationListener.canDetectOrientation()) {
            orientationListener.enable();
        }
    }

    public void pushRotation(int deg) {
        physicalRotation = deg;
        evalJs("window.TrackXUI && window.TrackXUI.setRotation(" + deg + ")");
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            applyGestureLock();
        }
    }

    @Override
    public void onConfigurationChanged(android.content.res.Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        applyGestureLock();
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        // Ignore accidental system back gestures; user exits via the EXIT button
    }

    @SuppressWarnings("deprecation")
    private void applyGestureLock() {
        View decor = getWindow().getDecorView();
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController ctrl = getWindow().getInsetsController();
            if (ctrl != null) {
                ctrl.hide(WindowInsets.Type.statusBars() | WindowInsets.Type.navigationBars());
                ctrl.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        } else {
            decor.setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                    | View.SYSTEM_UI_FLAG_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
            );
        }
        if (Build.VERSION.SDK_INT >= 29 && webView != null) {
            int w = getResources().getDisplayMetrics().widthPixels;
            int h = getResources().getDisplayMetrics().heightPixels;
            webView.setSystemGestureExclusionRects(Collections.singletonList(new Rect(0, 0, w, h)));
        }
    }

    @Override
    protected void onDestroy() {
        running.set(false);
        if (orientationListener != null) {
            orientationListener.disable();
        }
        disconnectInternal(false);
        if (multicastLock != null && multicastLock.isHeld()) {
            multicastLock.release();
        }
        if (wifiLock != null && wifiLock.isHeld()) {
            wifiLock.release();
        }
        bg.shutdownNow();
        sendPool.shutdownNow();
        super.onDestroy();
    }

    public void pushPhoneCode(String code) {
        evalJs("window.TrackXUI && window.TrackXUI.setPhoneCode('" + code + "')");
    }

    private void evalJs(final String script) {
        runOnUiThread(() -> {
            if (webView != null) {
                webView.evaluateJavascript(script, null);
            }
        });
    }

    private void startDiscoveryListener() {
        bg.execute(() -> {
            DatagramSocket sock = null;
            try {
                sock = new DatagramSocket(null);
                sock.setReuseAddress(true);
                sock.bind(new InetSocketAddress(DISCOVERY_PORT));
                byte[] buf = new byte[2048];
                while (running.get()) {
                    DatagramPacket pkt = new DatagramPacket(buf, buf.length);
                    sock.receive(pkt);
                    String msg = new String(pkt.getData(), pkt.getOffset(), pkt.getLength(), StandardCharsets.UTF_8);
                    JSONObject obj = new JSONObject(msg);
                    if (!"PING_MAC".equals(obj.optString("type")) || !"TrackX".equals(obj.optString("app"))) {
                        continue;
                    }
                    String ip = pkt.getAddress().getHostAddress();
                    JSONObject dev = new JSONObject();
                    dev.put("id", obj.optString("id", ip));
                    dev.put("name", obj.optString("name", "MacBook"));
                    dev.put("ip", ip);
                    dev.put("code", obj.optString("code", "0000"));
                    dev.put("tcpPort", obj.optInt("tcpPort", TCP_PORT));
                    dev.put("udpPort", obj.optInt("udpPort", UDP_CONTROL_PORT));
                    dev.put("mode", isUsbSubnet(ip) ? "usb" : "wireless");

                    final String quoted = JSONObject.quote(dev.toString());
                    evalJs("window.TrackXUI && window.TrackXUI.onDeviceFound(" + quoted + ")");
                }
            } catch (Exception ignored) {
            } finally {
                if (sock != null) sock.close();
            }
        });
    }

    private boolean isUsbSubnet(String ip) {
        return "127.0.0.1".equals(ip) || ip.startsWith("172.20.10.") || ip.startsWith("192.168.42.");
    }

    private void startUsbProbeLoop() {
        bg.execute(() -> {
            while (running.get()) {
                try {
                    Thread.sleep(1500);
                    if (connected.get() || connecting.get()) continue;
                    // Probe localhost for adb reverse tcp:47653 tcp:47653 (instant USB link)
                    Socket s = new Socket();
                    s.connect(new InetSocketAddress("127.0.0.1", TCP_PORT), 220);
                    s.close();
                    JSONObject usbDev = new JSONObject();
                    usbDev.put("id", "usb-local-adb");
                    usbDev.put("name", "MacBook (USB Direct)");
                    usbDev.put("ip", "127.0.0.1");
                    usbDev.put("code", "USB");
                    usbDev.put("tcpPort", TCP_PORT);
                    usbDev.put("udpPort", UDP_CONTROL_PORT);
                    usbDev.put("mode", "usb");
                    final String quoted = JSONObject.quote(usbDev.toString());
                    evalJs("window.TrackXUI && window.TrackXUI.onDeviceFound(" + quoted + ")");
                } catch (Exception ignored) {
                }
            }
        });
    }

    private void connectTo(String json) {
        if (connected.get() || !connecting.compareAndSet(false, true)) return;
        bg.execute(() -> {
            Socket s = null;
            try {
                JSONObject dev = new JSONObject(json);
                String ip = dev.getString("ip");
                int tcpPort = dev.optInt("tcpPort", TCP_PORT);
                int udpPort = dev.optInt("udpPort", UDP_CONTROL_PORT);
                String linkMode = dev.optString("mode", isUsbSubnet(ip) ? "usb" : mode);

                s = new Socket();
                s.setTcpNoDelay(true);
                s.connect(new InetSocketAddress(ip, tcpPort), 2500);

                // 1. ECDH P-256 HELLO
                KeyPair pair = TrackXCrypto.generateEphemeralP256();
                String pubB64 = Base64.encodeToString(TrackXCrypto.encodeX963(pair.getPublic()), Base64.NO_WRAP);

                JSONObject hello = new JSONObject();
                hello.put("type", "HELLO");
                hello.put("id", phoneId);
                hello.put("name", phoneName);
                hello.put("code", phoneCode);
                hello.put("mode", linkMode);
                hello.put("pub", pubB64);

                DataOutputStream out = new DataOutputStream(s.getOutputStream());
                out.write((hello.toString() + "\n").getBytes(StandardCharsets.UTF_8));
                out.flush();

                BufferedReader br = new BufferedReader(new InputStreamReader(s.getInputStream(), StandardCharsets.UTF_8));
                String ackLine = br.readLine();
                if (ackLine == null) throw new Exception("No HELLO_ACK");
                JSONObject ack = new JSONObject(ackLine);
                if (!"HELLO_ACK".equals(ack.optString("type"))) throw new Exception("Invalid HELLO_ACK");

                String macCode = ack.optString("code", "0000");
                String macName = ack.optString("name", dev.optString("name", "MacBook"));
                byte[] macPub = Base64.decode(ack.getString("pub"), Base64.DEFAULT);

                TrackXCrypto sessionCrypto = TrackXCrypto.deriveSession(pair, macPub, macCode, phoneCode);

                this.tcpSocket = s;
                this.tcpOut = out;
                this.crypto = sessionCrypto;
                this.peerAddress = InetAddress.getByName(ip);
                this.peerUdpPort = ack.optInt("udpPort", udpPort);
                this.udpSendSocket = new DatagramSocket();
                this.connected.set(true);
                this.connecting.set(false);

                JSONObject info = new JSONObject();
                info.put("name", macName);
                info.put("mode", linkMode);
                info.put("code", macCode);
                info.put("rtt", "usb".equals(linkMode) ? 1 : 2);
                final String quoted = JSONObject.quote(info.toString());
                evalJs("window.TrackXUI && window.TrackXUI.onConnected(" + quoted + ")");

                startLatencyLoop();
                readEncryptedTcpLoop(s);
            } catch (Exception e) {
                if (s != null) {
                    try { s.close(); } catch (Exception ignored) {}
                }
                connecting.set(false);
            }
        });
    }

    private void readEncryptedTcpLoop(Socket s) {
        try {
            DataInputStream dis = new DataInputStream(s.getInputStream());
            while (running.get() && connected.get()) {
                int len = dis.readInt();
                if (len < 24 || len > 65536) break;
                byte[] frame = new byte[len];
                dis.readFully(frame);
                TrackXCrypto c = this.crypto;
                if (c == null) break;
                byte[] plain = c.decryptPacket(frame);
                JSONObject obj = new JSONObject(new String(plain, StandardCharsets.UTF_8));
                if ("pong".equals(obj.optString("t"))) {
                    long ts = obj.optLong("ts", 0);
                    if (ts > 0) {
                        long rtt = Math.max(1, System.currentTimeMillis() - ts);
                        evalJs("window.TrackXUI && window.TrackXUI.onLatency(" + rtt + ")");
                    }
                }
            }
        } catch (Exception ignored) {
        } finally {
            disconnectInternal(true);
        }
    }

    private void startLatencyLoop() {
        bg.execute(() -> {
            while (running.get() && connected.get()) {
                try {
                    JSONObject ping = new JSONObject();
                    ping.put("t", "ping");
                    ping.put("ts", System.currentTimeMillis());
                    sendTcpEncrypted(ping.toString());
                    Thread.sleep(2000);
                } catch (Exception e) {
                    break;
                }
            }
        });
    }

    private void sendTcpEncrypted(String json) {
        sendPool.execute(() -> {
            try {
                TrackXCrypto c = this.crypto;
                DataOutputStream out = this.tcpOut;
                if (c == null || out == null) return;
                byte[] enc = c.encryptPacket(json.getBytes(StandardCharsets.UTF_8));
                out.writeInt(enc.length);
                out.write(enc);
                out.flush();
            } catch (Exception ignored) {
            }
        });
    }

    private void sendControl(String json) {
        if (!connected.get()) return;
        // Offline / hotspot optimization: send continuous cursor moves over encrypted UDP 47652
        // to eliminate TCP head-of-line blocking bursts; keep clicks, scrolls, gestures, and USB loopback on TCP.
        boolean isUsbLoopback = peerAddress != null && "127.0.0.1".equals(peerAddress.getHostAddress());
        boolean isMove = json.contains("\"t\":\"m\"") || json.contains("\"t\":\"dr\"");
        if (isMove && !isUsbLoopback) {
            sendPool.execute(() -> {
                try {
                    TrackXCrypto c = this.crypto;
                    DatagramSocket ds = this.udpSendSocket;
                    InetAddress addr = this.peerAddress;
                    if (c == null || ds == null || addr == null) return;
                    byte[] enc = c.encryptPacket(json.getBytes(StandardCharsets.UTF_8));
                    DatagramPacket pkt = new DatagramPacket(enc, enc.length, addr, peerUdpPort);
                    ds.send(pkt);
                } catch (Exception ignored) {
                }
            });
        } else {
            sendTcpEncrypted(json);
        }
    }

    private void disconnectInternal(boolean notifyUi) {
        connected.set(false);
        connecting.set(false);
        crypto = null;
        try { if (tcpSocket != null) tcpSocket.close(); } catch (Exception ignored) {}
        try { if (udpSendSocket != null) udpSendSocket.close(); } catch (Exception ignored) {}
        tcpSocket = null;
        tcpOut = null;
        udpSendSocket = null;
        if (notifyUi) {
            evalJs("window.TrackXUI && window.TrackXUI.onDisconnected()");
        }
    }

    @JavascriptInterface
    public void setMode(String m) {
        mode = "usb".equals(m) ? "usb" : "wireless";
    }

    @JavascriptInterface
    public void connect(String devJson) {
        connectTo(devJson);
    }

    @JavascriptInterface
    public void send(String packetJson) {
        sendControl(packetJson);
    }

    @JavascriptInterface
    public void disconnect() {
        disconnectInternal(false);
    }

    @JavascriptInterface
    public void exitApp() {
        disconnectInternal(false);
        runOnUiThread(() -> {
            try { stopLockTask(); } catch (Exception ignored) {}
            finishAndRemoveTask();
        });
    }

    @JavascriptInterface
    public void haptic(String style) {
        runOnUiThread(() -> {
            if (webView == null) return;
            int constant = "click".equals(style)
                ? HapticFeedbackConstants.KEYBOARD_TAP
                : HapticFeedbackConstants.CLOCK_TICK;
            webView.performHapticFeedback(constant);
        });
    }

    @JavascriptInterface
    public void rescan() {
        // Listener is always active; UI updates automatically as beacons arrive
    }
}
