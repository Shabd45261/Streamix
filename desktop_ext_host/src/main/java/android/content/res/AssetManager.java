package android.content.res;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Desktop AssetManager backed by the resource files extracted from a .cs3. */
public class AssetManager {
    public static class AssetInputStream extends InputStream {
        private final InputStream inner;
        public AssetInputStream(InputStream inner) { this.inner = inner; }
        @Override public int read() throws IOException { return inner.read(); }
        @Override public int read(byte[] b) throws IOException { return inner.read(b); }
        @Override public int read(byte[] b, int off, int len) throws IOException { return inner.read(b, off, len); }
        @Override public void close() throws IOException { inner.close(); }
    }

    private File baseDir;

    public AssetManager() {}

    public AssetManager(File baseDir) { this.baseDir = baseDir; }

    public void setBaseDir(File dir) { this.baseDir = dir; }

    private File resolve(String fileName) {
        if (baseDir == null || fileName == null) return null;
        String clean = fileName.replace('\\', '/');
        while (clean.startsWith("/")) clean = clean.substring(1);
        File direct = new File(baseDir, clean);
        if (direct.isFile()) return direct;
        if (!clean.startsWith("assets/")) {
            File nested = new File(baseDir, "assets/" + clean);
            if (nested.isFile()) return nested;
        }
        return null;
    }

    public InputStream open(String fileName) throws IOException {
        File f = resolve(fileName);
        if (f == null) throw new FileNotFoundException(fileName);
        return new AssetInputStream(new FileInputStream(f));
    }

    public InputStream open(String fileName, int accessMode) throws IOException { return open(fileName); }

    public String[] list(String path) throws IOException {
        if (baseDir == null) return new String[0];
        String clean = path == null ? "" : path.replace('\\', '/');
        while (clean.startsWith("/")) clean = clean.substring(1);
        File dir = new File(baseDir, clean);
        if (!dir.isDirectory()) {
            File nested = new File(baseDir, "assets/" + clean);
            if (nested.isDirectory()) dir = nested;
        }
        String[] names = dir.list();
        if (names == null) return new String[0];
        Arrays.sort(names);
        return names;
    }
}
