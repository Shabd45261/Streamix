package android.net;

import java.io.UnsupportedEncodingException;
import java.net.URI;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

/** Small android.net.Uri replacement backed by java.net.URI. */
public final class Uri {
    private final String raw;
    private final URI uri;

    private Uri(String raw) {
        this.raw = raw == null ? "" : raw;
        URI parsed;
        try {
            parsed = new URI(this.raw.replace(" ", "%20"));
        } catch (Exception e) {
            parsed = null;
        }
        this.uri = parsed;
    }

    public static Uri parse(String uriString) { return new Uri(uriString); }
    public static Uri fromFile(java.io.File file) { return new Uri(file.toURI().toString()); }

    private String part(java.util.function.Function<URI, String> f) {
        try { return uri == null ? null : f.apply(uri); } catch (Exception e) { return null; }
    }

    public String getScheme() { return part(URI::getScheme); }
    public String getHost() { return part(URI::getHost); }
    public String getPath() { return part(URI::getPath); }
    public String getQuery() { return part(URI::getQuery); }
    public String getFragment() { return part(URI::getFragment); }
    public String getUserInfo() { return part(URI::getUserInfo); }
    public String getAuthority() { return part(URI::getAuthority); }
    public int getPort() { int p = part(u -> String.valueOf(u.getPort())) == null ? -1 : uri.getPort(); return p; }
    public boolean isHierarchical() { return getScheme() == null || getAuthority() != null || (getPath() != null && getPath().startsWith("/")); }

    public String getQueryParameter(String key) {
        String q = getQuery();
        if (q == null) return null;
        for (String pair : q.split("&")) {
            int i = pair.indexOf('=');
            String name = i >= 0 ? pair.substring(0, i) : pair;
            if (decode(name).equals(key)) return i >= 0 ? decode(pair.substring(i + 1)) : "";
        }
        return null;
    }

    public java.util.Set<String> getQueryParameterNames() {
        java.util.LinkedHashSet<String> out = new java.util.LinkedHashSet<>();
        String q = getQuery();
        if (q == null) return out;
        for (String pair : q.split("&")) {
            int i = pair.indexOf('=');
            out.add(decode(i >= 0 ? pair.substring(0, i) : pair));
        }
        return out;
    }

    private static String decode(String s) {
        try { return URLDecoder.decode(s, "UTF-8"); } catch (Exception e) { return s; }
    }

    public static String encode(String s) {
        try { return URLEncoder.encode(s, "UTF-8").replace("+", "%20"); } catch (UnsupportedEncodingException e) { return s; }
    }

    public Uri buildUpon() { return new Builder(raw).build(); }

    @Override public String toString() { return raw; }
    @Override public boolean equals(Object o) { return o instanceof Uri && ((Uri) o).raw.equals(raw); }
    @Override public int hashCode() { return raw.hashCode(); }

    public static final class Builder {
        private final StringBuilder sb;
        public Builder() { sb = new StringBuilder(); }
        Builder(String initial) { sb = new StringBuilder(initial == null ? "" : initial); }
        public Builder scheme(String s) { return this; }
        public Builder authority(String s) { return this; }
        public Builder encodedAuthority(String s) { return this; }
        public Builder path(String s) { return this; }
        public Builder appendPath(String s) { return this; }
        public Builder appendEncodedPath(String s) { return this; }
        public Builder query(String s) { return this; }
        public Builder appendQueryParameter(String k, String v) {
            if (sb.indexOf("?") < 0) sb.append('?'); else if (!sb.toString().endsWith("?") && !sb.toString().endsWith("&")) sb.append('&');
            sb.append(encode(k)).append('=').append(encode(v == null ? "" : v));
            return this;
        }
        public Builder fragment(String s) { return this; }
        public Uri build() { return new Uri(sb.toString()); }
    }
}
