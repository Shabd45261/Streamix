package android.widget;

import android.content.Context;

/** Routes toast text to stderr; the host does not draw UI. */
public class Toast {
    public static final int LENGTH_SHORT = 0;
    public static final int LENGTH_LONG = 1;

    private final CharSequence text;

    private Toast(CharSequence text) { this.text = text; }

    public static Toast makeText(Context context, CharSequence text, int duration) { return new Toast(text); }
    public static Toast makeText(Context context, int resId, int duration) { return new Toast(""); }
    public void show() { System.err.println("[toast] " + text); }
    public void cancel() {}
    public void setText(CharSequence text) {}
}
