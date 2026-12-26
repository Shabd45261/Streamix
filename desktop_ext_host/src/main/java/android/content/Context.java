package android.content;

import android.content.res.AssetManager;
import android.content.res.Resources;

import java.io.File;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Minimal desktop Context. Extensions occasionally touch the context they are
 * handed in Plugin.load(context); the storage-backed members are real enough
 * to read and write preferences on disk.
 */
public class Context {
    public static final int MODE_PRIVATE = 0;
    public static final int MODE_APPEND = 32768;
    public static final String LAYOUT_INFLATER_SERVICE = "layout_inflater";
    public static final String WINDOW_SERVICE = "window";
    public static final String ACTIVITY_SERVICE = "activity";
    public static final String CONNECTIVITY_SERVICE = "connectivity";

    private final File dataDir;
    private final Map<String, SharedPreferences> prefs = new ConcurrentHashMap<>();
    private Resources resources = new Resources();
    private AssetManager assets = new AssetManager();

    public Context() {
        this(new File(System.getProperty("streamix.workdir", System.getProperty("java.io.tmpdir")), "context"));
        getDataDir().mkdirs();
    }

    public Context(File dataDir) {
        this.dataDir = dataDir;
    }

    public File getDataDir() { return dataDir; }
    public File getFilesDir() { File f = new File(dataDir, "files"); f.mkdirs(); return f; }
    public File getCacheDir() { File f = new File(dataDir, "cache"); f.mkdirs(); return f; }
    public File getExternalFilesDir(String type) { return getFilesDir(); }
    public File getExternalCacheDir() { return getCacheDir(); }
    public String getPackageName() { return "com.streamix.app"; }
    public Resources getResources() { return resources; }
    public AssetManager getAssets() { return assets; }

    /** Points the asset and string-resource lookups at an unpacked extension resource dir. */
    public void useResourceDir(File dir) {
        resources = new Resources(dir);
        assets = new AssetManager(dir);
    }
    public android.content.pm.PackageManager getPackageManager() { return new android.content.pm.PackageManager(); }
    public Context getApplicationContext() { return this; }
    public Object getSystemService(String name) {
        if (LAYOUT_INFLATER_SERVICE.equals(name)) return new android.view.LayoutInflater(this);
        return null;
    }
    public void startActivity(android.content.Intent intent) {}

    public SharedPreferences getSharedPreferences(String name, int mode) {
        return prefs.computeIfAbsent(name, n -> new FileSharedPreferences(new File(getDataDir(), "shared_prefs/" + n + ".properties")));
    }

    /** Simple java.util.Properties-backed SharedPreferences. */
    static final class FileSharedPreferences implements SharedPreferences {
        private final File file;
        private final java.util.Properties props = new java.util.Properties();

        FileSharedPreferences(File file) {
            this.file = file;
            try {
                if (file.exists()) try (java.io.FileInputStream in = new java.io.FileInputStream(file)) { props.load(in); }
            } catch (Exception ignored) {}
        }

        private synchronized void save() {
            try {
                File parent = file.getParentFile();
                if (parent != null) parent.mkdirs();
                try (java.io.FileOutputStream out = new java.io.FileOutputStream(file)) { props.store(out, "streamix"); }
            } catch (Exception ignored) {}
        }

        @Override public Map<String, ?> getAll() { return new HashMap<String, Object>(); }
        @Override public String getString(String key, String defValue) { String v = props.getProperty(key); return v == null ? defValue : v; }
        @Override public Set<String> getStringSet(String key, Set<String> defValues) {
            String v = props.getProperty(key);
            if (v == null) return defValues;
            Set<String> out = new HashSet<>();
            for (String s : v.split("\u0001")) if (!s.isEmpty()) out.add(s);
            return out;
        }
        @Override public int getInt(String key, int defValue) { try { String v = props.getProperty(key); return v == null ? defValue : Integer.parseInt(v); } catch (Exception e) { return defValue; } }
        @Override public long getLong(String key, long defValue) { try { String v = props.getProperty(key); return v == null ? defValue : Long.parseLong(v); } catch (Exception e) { return defValue; } }
        @Override public float getFloat(String key, float defValue) { try { String v = props.getProperty(key); return v == null ? defValue : Float.parseFloat(v); } catch (Exception e) { return defValue; } }
        @Override public boolean getBoolean(String key, boolean defValue) { String v = props.getProperty(key); return v == null ? defValue : Boolean.parseBoolean(v); }
        @Override public boolean contains(String key) { return props.containsKey(key); }
        @Override public Editor edit() { return new EditorImpl(); }

        final class EditorImpl implements Editor {
            private final Map<String, Object> pending = new HashMap<>();
            private boolean clear = false;
            @Override public Editor putString(String key, String value) { pending.put(key, value == null ? REMOVE : value); return this; }
            @Override public Editor putStringSet(String key, Set<String> values) {
                if (values == null) { pending.put(key, REMOVE); return this; }
                pending.put(key, String.join("\u0001", values));
                return this;
            }
            @Override public Editor putInt(String key, int value) { pending.put(key, Integer.toString(value)); return this; }
            @Override public Editor putLong(String key, long value) { pending.put(key, Long.toString(value)); return this; }
            @Override public Editor putFloat(String key, float value) { pending.put(key, Float.toString(value)); return this; }
            @Override public Editor putBoolean(String key, boolean value) { pending.put(key, Boolean.toString(value)); return this; }
            @Override public Editor remove(String key) { pending.put(key, REMOVE); return this; }
            @Override public Editor clear() { clear = true; return this; }
            private void applyChanges() {
                synchronized (FileSharedPreferences.this) {
                    if (clear) props.clear();
                    for (Map.Entry<String, Object> e : pending.entrySet()) {
                        if (e.getValue() == REMOVE) props.remove(e.getKey()); else props.put(e.getKey(), e.getValue());
                    }
                    save();
                }
            }
            @Override public boolean commit() { applyChanges(); return true; }
            @Override public void apply() { applyChanges(); }
        }

        private static final Object REMOVE = new Object();
    }
}
