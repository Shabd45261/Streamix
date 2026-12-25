package androidx.appcompat.app;

import android.app.Activity;

/** Desktop stand-in so extensions that host settings in an AppCompatActivity link. */
public class AppCompatActivity extends Activity {
    public ActionBar getSupportActionBar() { return null; }
    public void setSupportActionBar(Object toolbar) {}
    public void supportInvalidateOptionsMenu() {}
}
