package android.widget;

import android.content.Context;
import android.util.AttributeSet;
import android.view.View;

/** Inert CompoundButton stand-in. */
public class CompoundButton extends View {
    private boolean checked = false;

    public CompoundButton(Context context) { super(context); }
    public CompoundButton(Context context, AttributeSet attrs) { super(context, attrs); }
    public CompoundButton(Context context, AttributeSet attrs, int defStyleAttr) { super(context, attrs, defStyleAttr); }

    public boolean isChecked() { return checked; }
    public void setChecked(boolean checked) { this.checked = checked; }
    public void toggle() { checked = !checked; }
    public void setOnCheckedChangeListener(OnCheckedChangeListener listener) { this.listener = listener; }
    public void setButtonTintList(android.content.res.ColorStateList tint) {}

    private OnCheckedChangeListener listener;

    public interface OnCheckedChangeListener {
        void onCheckedChanged(CompoundButton buttonView, boolean isChecked);
    }
}
