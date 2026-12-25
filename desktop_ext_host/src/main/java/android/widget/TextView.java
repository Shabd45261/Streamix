package android.widget;

import android.content.Context;
import android.text.Editable;
import android.util.AttributeSet;
import android.view.View;

/** Inert TextView stand-in (settings screens are never rendered on desktop). */
public class TextView extends View {
    private CharSequence text = "";
    private float textSize = 14f;
    private int textColor = 0xFF000000;
    private int gravity = 0;

    public TextView(Context context) { super(context); }
    public TextView(Context context, AttributeSet attrs) { super(context, attrs); }
    public TextView(Context context, AttributeSet attrs, int defStyleAttr) { super(context, attrs, defStyleAttr); }

    public CharSequence getText() { return text; }
    public void setText(CharSequence text) { this.text = text == null ? "" : text; }
    public void setText(int resid) { this.text = ""; }
    public void setTextSize(float size) { this.textSize = size; }
    public void setTextSize(int unit, float size) { this.textSize = size; }
    public void setTextColor(int color) { this.textColor = color; }
    public void setTextColor(android.content.res.ColorStateList colors) {}
    public float getTextSize() { return textSize; }
    public int getCurrentTextColor() { return textColor; }
    public void setTypeface(android.graphics.Typeface tf) {}
    public void setTypeface(android.graphics.Typeface tf, int style) {}
    public void setGravity(int gravity) { this.gravity = gravity; }
    public int getGravity() { return gravity; }
    public void setMaxLines(int maxlines) {}
    public void setMaxWidth(int maxPixels) {}
    public void setSingleLine() {}
    public void setSingleLine(boolean singleLine) {}
    public void setAllCaps(boolean allCaps) {}
    public void setEllipsize(android.text.TextUtils.TruncateAt where) {}
    public void setTextIsSelectable(boolean selectable) {}
    public void setLineSpacing(float add, float mult) {}
    public void setLetterSpacing(float letterSpacing) {}
    public void setTextColor(android.content.res.ColorStateList colors, android.content.res.ColorStateList hintColors) {}
    public void setHint(CharSequence hint) {}
    public void setHintTextColor(int color) {}
    public int getLineHeight() { return 0; }
    public int getLineCount() { return 0; }
    public int getBaseline() { return -1; }
    public void append(CharSequence text) { setText(String.valueOf(this.text) + text); }
}
