package android.content;

import android.net.Uri;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;

/** Small android.content.Intent stand-in for extensions that launch intents. */
public class Intent {
    private String action;
    private Uri data;
    private String type;
    private final Map<String, Object> extras = new LinkedHashMap<>();

    public Intent() {}
    public Intent(String action) { this.action = action; }
    public Intent(String action, Uri uri) { this.action = action; this.data = uri; }
    public Intent(Context packageContext, Class<?> cls) {}

    public String getAction() { return action; }
    public Intent setAction(String action) { this.action = action; return this; }
    public Uri getData() { return data; }
    public Intent setData(Uri data) { this.data = data; return this; }
    public String getType() { return type; }
    public Intent setType(String type) { this.type = type; return this; }
    public Intent setFlags(int flags) { return this; }
    public Intent addFlags(int flags) { return this; }
    public Intent putExtra(String name, String value) { extras.put(name, value); return this; }
    public Intent putExtra(String name, int value) { extras.put(name, value); return this; }
    public Intent putExtra(String name, boolean value) { extras.put(name, value); return this; }
    public Intent putExtra(String name, long value) { extras.put(name, value); return this; }
    public Intent putExtra(String name, double value) { extras.put(name, value); return this; }
    public Intent putStringArrayListExtra(String name, ArrayList<String> value) { extras.put(name, value); return this; }
    public Intent putExtras(Intent other) { if (other != null) extras.putAll(other.extras); return this; }
    public String getStringExtra(String name) { Object v = extras.get(name); return v instanceof String ? (String) v : null; }
    public int getIntExtra(String name, int def) { Object v = extras.get(name); return v instanceof Integer ? (Integer) v : def; }
    public boolean getBooleanExtra(String name, boolean def) { Object v = extras.get(name); return v instanceof Boolean ? (Boolean) v : def; }
    public ArrayList<String> getStringArrayListExtra(String name) {
        Object v = extras.get(name);
        @SuppressWarnings("unchecked") ArrayList<String> list = (ArrayList<String>) v;
        return list;
    }
}
