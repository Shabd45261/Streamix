package android.os;

public class Handler {
    public Handler() {}
    public Handler(Looper looper) {}

    public boolean post(Runnable r) {
        if (r == null) return false;
        Thread t = new Thread(r);
        t.setDaemon(true);
        t.start();
        return true;
    }
    public boolean postDelayed(Runnable r, long delayMillis) {
        if (r == null) return false;
        Thread t = new Thread(() -> {
            try { Thread.sleep(Math.max(0, delayMillis)); } catch (InterruptedException ignored) {}
            r.run();
        });
        t.setDaemon(true);
        t.start();
        return true;
    }
    public void removeCallbacks(Runnable r) {}
    public void removeCallbacksAndMessages(Object token) {}
}
