package android.content.res;

public class Resources {
    public static class NotFoundException extends RuntimeException {
        public NotFoundException() {}
        public NotFoundException(String name) { super(name); }
    }
    public String getString(int id) { throw new NotFoundException("String resource " + id + " is not available on desktop"); }
    public String getString(int id, Object... formatArgs) { return String.format(getString(id), formatArgs); }
    public int getIdentifier(String name, String defType, String defPackage) { return 0; }
    public String getResourceName(int resid) { return "res/" + resid; }
}
