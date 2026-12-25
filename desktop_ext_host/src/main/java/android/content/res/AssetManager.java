package android.content.res;

public class AssetManager {
    public static class AssetInputStream extends java.io.InputStream {
        private final java.io.InputStream inner;
        public AssetInputStream(java.io.InputStream inner) { this.inner = inner; }
        @Override public int read() throws java.io.IOException { return inner.read(); }
        @Override public int read(byte[] b) throws java.io.IOException { return inner.read(b); }
        @Override public int read(byte[] b, int off, int len) throws java.io.IOException { return inner.read(b, off, len); }
        @Override public void close() throws java.io.IOException { inner.close(); }
    }
    public java.io.InputStream open(String fileName) throws java.io.IOException { throw new java.io.FileNotFoundException(fileName); }
    public java.io.InputStream open(String fileName, int accessMode) throws java.io.IOException { return open(fileName); }
    public String[] list(String path) throws java.io.IOException { return new String[0]; }
}
