package android.view;

import android.content.Context;

/** Inert LayoutInflater: settings layouts are never inflated on desktop. */
public class LayoutInflater {
    private final Context context;

    public LayoutInflater(Context context) { this.context = context; }
    public static LayoutInflater from(Context context) { return new LayoutInflater(context); }
    public Context getContext() { return context; }
    public View inflate(int resource, ViewGroup root) { return inflate(resource, root, false); }
    public View inflate(int resource, ViewGroup root, boolean attachToRoot) {
        return root != null ? root : new ViewGroup(context) {};
    }
}
