package android.view;

public class Window {
    public View getDecorView() { return new View(); }
    public void setStatusBarColor(int color) {}
    public void setNavigationBarColor(int color) {}
    public android.view.InsetsController getInsetsController() { return new android.view.InsetsController(); }
}
