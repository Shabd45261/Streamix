package android.app;

import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.view.View;
import android.view.Window;

/**
 * Minimal desktop stand-in for android.app.Activity. Extensions reference
 * activities for their settings screens; those screens are never rendered on
 * desktop, but the classes must resolve when a plugin class is loaded.
 */
public class Activity extends Context {
    private boolean finishing = false;
    private Window window = new Window();

    public void onCreate(Bundle savedInstanceState) {}
    public void onStart() {}
    public void onResume() {}
    public void onPause() {}
    public void onStop() {}
    public void onDestroy() {}

    public void setContentView(int layoutResID) {}
    public void setContentView(View view) {}
    public void setContentView(View view, android.view.ViewGroup.LayoutParams params) {}
    public <T extends View> T findViewById(int id) { return null; }
    public Window getWindow() { return window; }
    public void runOnUiThread(Runnable action) { if (action != null) action.run(); }
    public void finish() { finishing = true; }
    public boolean isFinishing() { return finishing; }
    public boolean isDestroyed() { return false; }
    public void requestWindowFeature(int featureId) {}
    public void setTitle(CharSequence title) {}
    public void setTitle(int titleId) {}
    public void startActivity(Intent intent) {}
    public void startActivityForResult(Intent intent, int requestCode) {}
    public void setResult(int resultCode) {}
    public void overridePendingTransition(int enterAnim, int exitAnim) {}
    public android.view.MenuInflater getMenuInflater() { return new android.view.MenuInflater(); }
}
