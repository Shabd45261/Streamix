package android.view;

/** Inert WindowInsetsController for extensions that touch system bars. */
public class InsetsController {
    public static final int APPEARANCE_LIGHT_STATUS_BARS = 8;
    public static final int APPEARANCE_LIGHT_NAVIGATION_BARS = 16;
    public void hide(int types) {}
    public void show(int types) {}
    public void setSystemBarsAppearance(int appearance, int mask) {}
}
