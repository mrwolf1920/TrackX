package com.trackx.app;

import android.webkit.WebView;
import android.webkit.WebViewClient;

public final class TrackXWebClient extends WebViewClient {
    private final MainActivity activity;
    private final String phoneCode;

    public TrackXWebClient(MainActivity activity, String phoneCode) {
        this.activity = activity;
        this.phoneCode = phoneCode;
    }

    @Override
    public void onPageFinished(WebView view, String url) {
        activity.pushPhoneCode(phoneCode);
    }
}
