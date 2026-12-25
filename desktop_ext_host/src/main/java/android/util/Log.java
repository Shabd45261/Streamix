package android.util;

/** Desktop stand-in for Android's logger: everything goes to stderr. */
public final class Log {
    private Log() {}

    public static int v(String tag, String msg) { return println("V", tag, msg, null); }
    public static int v(String tag, String msg, Throwable tr) { return println("V", tag, msg, tr); }
    public static int d(String tag, String msg) { return println("D", tag, msg, null); }
    public static int d(String tag, String msg, Throwable tr) { return println("D", tag, msg, tr); }
    public static int i(String tag, String msg) { return println("I", tag, msg, null); }
    public static int i(String tag, String msg, Throwable tr) { return println("I", tag, msg, tr); }
    public static int w(String tag, String msg) { return println("W", tag, msg, null); }
    public static int w(String tag, String msg, Throwable tr) { return println("W", tag, msg, tr); }
    public static int w(String tag, Throwable tr) { return println("W", tag, "", tr); }
    public static int e(String tag, String msg) { return println("E", tag, msg, null); }
    public static int e(String tag, String msg, Throwable tr) { return println("E", tag, msg, tr); }
    public static int wtf(String tag, String msg) { return println("E", tag, msg, null); }
    public static int wtf(String tag, Throwable tr) { return println("E", tag, "", tr); }
    public static int wtf(String tag, String msg, Throwable tr) { return println("E", tag, msg, tr); }

    public static boolean isLoggable(String tag, int level) { return true; }
    public static String getStackTraceString(Throwable tr) {
        if (tr == null) return "";
        java.io.StringWriter sw = new java.io.StringWriter();
        tr.printStackTrace(new java.io.PrintWriter(sw));
        return sw.toString();
    }

    private static int println(String level, String tag, String msg, Throwable tr) {
        System.err.println("[$level/$tag] " + msg + (tr != null ? "\n" + getStackTraceString(tr) : ""));
        return 0;
    }
}
