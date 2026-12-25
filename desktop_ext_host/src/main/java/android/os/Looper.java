package android.os;

/** Desktop stand-in: one shared "main" looper that runs callbacks inline. */
public final class Looper {
    private static final Looper MAIN = new Looper();

    private Looper() {}

    public static Looper getMainLooper() { return MAIN; }
    public static Looper myLooper() { return MAIN; }
    public Thread getThread() { return Thread.currentThread(); }
    public void quit() {}
    public void quitSafely() {}
}
