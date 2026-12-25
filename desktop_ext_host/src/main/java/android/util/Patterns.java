package android.util;

import java.util.regex.Pattern;

public final class Patterns {
    private Patterns() {}
    public static final Pattern WEB_URL = Pattern.compile("(https?|ftp)://[^\\s]+", Pattern.CASE_INSENSITIVE);
    public static final Pattern EMAIL_ADDRESS = Pattern.compile("[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}", Pattern.CASE_INSENSITIVE);
    public static final Pattern PHONE = Pattern.compile("\\+?[0-9][0-9\\-(). ]{4,}");
    public static final Pattern DOMAIN_NAME = Pattern.compile("[A-Z0-9.-]+\\.[A-Z]{2,}", Pattern.CASE_INSENSITIVE);
}
