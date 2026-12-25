package android.text;

public interface Editable extends CharSequence, Appendable {
    Editable replace(int st, int en, CharSequence source, int start, int end);
    Editable delete(int st, int en);
    Editable insert(int where, CharSequence text, int start, int end);
    Editable append(CharSequence text);
    Editable append(CharSequence text, int start, int end);
    Editable append(char text);
    void clear();
    void clearSpans();
}
