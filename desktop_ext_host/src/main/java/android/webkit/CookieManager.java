package android.webkit;

import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/** In-memory cookie jar so extensions that prime cookies per host do not crash. */
public final class CookieManager {
    private static final CookieManager INSTANCE = new CookieManager();
    private final Map<String, String> cookies = new ConcurrentHashMap<>();

    private CookieManager() {}
    public static CookieManager getInstance() { return INSTANCE; }

    public void setCookie(String url, String value) { setCookie(url, value, null); }
    public void setCookie(String url, String value, ValueCallback<Boolean> callback) {
        if (url != null && value != null) cookies.put(url, value);
        if (callback != null) callback.onReceiveValue(true);
    }
    public String getCookie(String url) { return url == null ? null : cookies.get(url); }
    public String getCookie(String url, boolean privateBrowsing) { return getCookie(url); }
    public void removeAllCookies(ValueCallback<Boolean> callback) { cookies.clear(); if (callback != null) callback.onReceiveValue(true); }
    public void removeSessionCookies(ValueCallback<Boolean> callback) { if (callback != null) callback.onReceiveValue(true); }
    public void flush() {}
    public boolean acceptCookie() { return true; }
    public void setAcceptCookie(boolean accept) {}
    public void setAcceptThirdPartyCookies(Object webview, boolean accept) {}
}
