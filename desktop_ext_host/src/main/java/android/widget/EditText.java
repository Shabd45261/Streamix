package android.widget;

import android.content.Context;
import android.text.Editable;
import android.util.AttributeSet;

/** Editable text field stand-in. */
public class EditText extends TextView {
    private String inputTypeName = "";
    private boolean singleLine = true;

    public EditText(Context context) { super(context); }
    public EditText(Context context, AttributeSet attrs) { super(context, attrs); }
    public EditText(Context context, AttributeSet attrs, int defStyleAttr) { super(context, attrs, defStyleAttr); }

    public void setInputType(int type) { this.inputTypeName = String.valueOf(type); }
    public void setSingleLine(boolean singleLine) { this.singleLine = singleLine; }
    public void setHint(CharSequence hint) {}
    public void selectAll() {}
    public void setSelection(int index) {}
    public void setSelection(int start, int stop) {}
}
