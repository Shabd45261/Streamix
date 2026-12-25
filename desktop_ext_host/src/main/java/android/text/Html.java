package android.text;

/** Minimal Html facade: strips/converts tags without pulling in Android. */
public final class Html {
    private Html() {}

    public static final int FROM_HTML_MODE_LEGACY = 0;
    public static final int FROM_HTML_MODE_COMPACT = 63;
    public static final int FROM_HTML_OPTION_USE_CSS_COLORS = 256;

    public static String fromHtml(String source) { return fromHtml(source, FROM_HTML_MODE_LEGACY); }

    public static String fromHtml(String source, int flags) {
        if (source == null) return "";
        String s = source
                .replaceAll("(?is)<(script|style)[^>]*>.*?</\\1>", "")
                .replaceAll("(?i)<br\\s*/?>", "\n")
                .replaceAll("(?i)</p>", "\n")
                .replaceAll("(?i)<li[^>]*>", "\n• ")
                .replaceAll("(?s)<[^>]*>", "");
        return s.replace("&nbsp;", " ")
                .replace("&amp;", "&")
                .replace("&lt;", "<")
                .replace("&gt;", ">")
                .replace("&quot;", "\"")
                .replace("&#39;", "'")
                .replace("&#x27;", "'")
                .replaceAll("[ \\t\\x0B\\f]+", " ")
                .replaceAll("\\n{3,}", "\n\n")
                .trim();
    }

    public static String escapeHtml(CharSequence text) {
        return TextUtils.htmlEncode(text == null ? "" : text.toString());
    }
}
