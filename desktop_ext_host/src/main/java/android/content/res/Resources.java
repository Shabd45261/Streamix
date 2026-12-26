package android.content.res;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Desktop Resources that resolves simple string resources from res/values/strings.xml. */
public class Resources {
    public static class NotFoundException extends RuntimeException {
        public NotFoundException() {}
        public NotFoundException(String name) { super(name); }
    }

    private final Map<String, Integer> ids = new LinkedHashMap<>();
    private final List<String> values = new ArrayList<>();

    public Resources() {}

    public Resources(File resDir) {
        load(resDir);
    }

    public void load(File resDir) {
        ids.clear();
        values.clear();
        if (resDir == null) return;
        File[] candidates = new File[] {
            new File(resDir, "res/values/strings.xml"),
            new File(resDir, "values/strings.xml"),
            new File(resDir, "resources/res/values/strings.xml"),
        };
        for (File file : candidates) {
            if (!file.isFile()) continue;
            try (InputStream in = new FileInputStream(file)) {
                byte[] data = in.readAllBytes();
                String text = new String(data, java.nio.charset.StandardCharsets.UTF_8);
                Pattern p = Pattern.compile("<string\\s+[^>]*name=\"([^\"]+)\"[^>]*>(.*?)</string>", Pattern.DOTALL);
                Matcher m = p.matcher(text);
                while (m.find()) {
                    String name = m.group(1);
                    String value = m.group(2)
                        .replace("\\'", "'")
                        .replace("\\\"", "\"")
                        .replace("\\n", "\n")
                        .replace("&amp;", "&")
                        .replace("&lt;", "<")
                        .replace("&gt;", ">");
                    values.add(value);
                    ids.put(name, values.size());
                }
            } catch (Throwable ignored) {}
            break;
        }
    }

    public String getString(int id) {
        if (id >= 1 && id <= values.size()) return values.get(id - 1);
        throw new NotFoundException("String resource " + id + " is not available on desktop");
    }

    public String getString(int id, Object... formatArgs) {
        try {
            return String.format(getString(id), formatArgs);
        } catch (Exception e) {
            return getString(id);
        }
    }

    public int getIdentifier(String name, String defType, String defPackage) {
        Integer id = ids.get(name);
        return id == null ? 0 : id;
    }

    public String getResourceName(int resid) {
        for (Map.Entry<String, Integer> e : ids.entrySet()) {
            if (e.getValue() == resid) return "res/values/" + e.getKey();
        }
        return "res/" + resid;
    }
}
