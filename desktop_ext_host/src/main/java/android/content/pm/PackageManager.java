package android.content.pm;

public class PackageManager {
    public static class NameNotFoundException extends Exception {
        public NameNotFoundException() {}
        public NameNotFoundException(String name) { super(name); }
    }
    public android.content.pm.PackageInfo getPackageInfo(String packageName, int flags) throws NameNotFoundException {
        PackageInfo info = new PackageInfo();
        info.packageName = packageName;
        info.versionName = "1.2.0";
        info.versionCode = 300;
        return info;
    }
}
