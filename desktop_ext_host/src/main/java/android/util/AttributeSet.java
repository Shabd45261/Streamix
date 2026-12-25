package android.util;

public interface AttributeSet {
    int getAttributeCount();
    String getAttributeName(int index);
    String getAttributeValue(int index);
    String getAttributeValue(String namespace, String name);
    int getAttributeIntValue(String namespace, String name, int defaultValue);
    boolean getAttributeBooleanValue(String namespace, String name, boolean defaultValue);
    float getAttributeFloatValue(String namespace, String name, float defaultValue);
    String getIdAttribute();
    String getClassAttribute();
    String getStyleAttribute();
}
