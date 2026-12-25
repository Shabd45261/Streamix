package android.os;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

/** Map-backed android.os.Bundle stand-in. */
public class Bundle {
    private final Map<String, Object> values = new LinkedHashMap<>();

    public Bundle() {}
    public Bundle(int capacity) {}
    public Bundle(Bundle other) { if (other != null) values.putAll(other.values); }

    public int size() { return values.size(); }
    public boolean isEmpty() { return values.isEmpty(); }
    public boolean containsKey(String key) { return values.containsKey(key); }
    public Object get(String key) { return values.get(key); }
    public void putAll(Bundle bundle) { if (bundle != null) values.putAll(bundle.values); }
    public Set<String> keySet() { return values.keySet(); }
    public void clear() { values.clear(); }
    public void remove(String key) { values.remove(key); }

    public void putString(String key, String value) { values.put(key, value); }
    public String getString(String key) { return getString(key, null); }
    public String getString(String key, String def) { Object v = values.get(key); return v instanceof String ? (String) v : def; }
    public void putInt(String key, int value) { values.put(key, value); }
    public int getInt(String key) { return getInt(key, 0); }
    public int getInt(String key, int def) { Object v = values.get(key); return v instanceof Integer ? (Integer) v : def; }
    public void putLong(String key, long value) { values.put(key, value); }
    public long getLong(String key) { return getLong(key, 0L); }
    public long getLong(String key, long def) { Object v = values.get(key); return v instanceof Long ? (Long) v : def; }
    public void putBoolean(String key, boolean value) { values.put(key, value); }
    public boolean getBoolean(String key) { return getBoolean(key, false); }
    public boolean getBoolean(String key, boolean def) { Object v = values.get(key); return v instanceof Boolean ? (Boolean) v : def; }
    public void putFloat(String key, float value) { values.put(key, value); }
    public float getFloat(String key, float def) { Object v = values.get(key); return v instanceof Float ? (Float) v : def; }
    public void putDouble(String key, double value) { values.put(key, value); }
    public double getDouble(String key, double def) { Object v = values.get(key); return v instanceof Double ? (Double) v : def; }
    public void putStringArrayList(String key, java.util.ArrayList<String> value) { values.put(key, value); }
    public java.util.ArrayList<String> getStringArrayList(String key) {
        Object v = values.get(key);
        @SuppressWarnings("unchecked") java.util.ArrayList<String> list = (java.util.ArrayList<String>) v;
        return list;
    }
    public void putSerializable(String key, java.io.Serializable value) { values.put(key, value); }
    public java.io.Serializable getSerializable(String key) {
        Object v = values.get(key);
        return v instanceof java.io.Serializable ? (java.io.Serializable) v : null;
    }
}
