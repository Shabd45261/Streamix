package android.content.res;

import java.io.IOException;

/** Minimal XmlResourceParser surface used by extensions that parse XML resources. */
public interface XmlResourceParser extends AutoCloseable {
    int START_DOCUMENT = 0;
    int END_DOCUMENT = 1;
    int START_TAG = 2;
    int END_TAG = 3;
    int TEXT = 4;
    int next() throws IOException;
    int nextTag() throws IOException;
    String getName();
    String getText();
    String getAttributeValue(String namespace, String name);
    int getAttributeCount();
    String getAttributeName(int index);
    String getAttributeValue(int index);
    int getEventType();
    void close();
}
