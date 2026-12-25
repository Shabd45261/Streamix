package android.view;

import android.content.Context;
import android.content.res.Resources;
import android.graphics.drawable.Drawable;
import android.util.AttributeSet;

/**
 * Inert android.view.View stand-in. Extensions build settings screens from
 * Android views; on desktop those screens are never shown, but the classes
 * they construct must exist and tolerate calls.
 */
public class View {
    public static final int VISIBLE = 0;
    public static final int INVISIBLE = 4;
    public static final int GONE = 8;

    private int visibility = VISIBLE;
    private int id = -1;
    private Object tag;
    private float alpha = 1f;
    private Context context;

    public View() { this(null); }
    public View(Context context) { this.context = context; }
    public View(Context context, AttributeSet attrs) { this.context = context; }
    public View(Context context, AttributeSet attrs, int defStyleAttr) { this.context = context; }

    public Context getContext() { return context; }
    public Resources getResources() { return context == null ? new Resources() : context.getResources(); }
    public int getId() { return id; }
    public void setId(int id) { this.id = id; }
    public Object getTag() { return tag; }
    public void setTag(Object tag) { this.tag = tag; }
    public int getVisibility() { return visibility; }
    public void setVisibility(int visibility) { this.visibility = visibility; }
    public float getAlpha() { return alpha; }
    public void setAlpha(float alpha) { this.alpha = alpha; }
    public void setEnabled(boolean enabled) {}
    public boolean isEnabled() { return true; }
    public void setSelected(boolean selected) {}
    public void setClickable(boolean clickable) {}
    public void setFocusable(boolean focusable) {}
    public void setBackgroundColor(int color) {}
    public void setBackgroundResource(int resid) {}
    public void setBackground(Drawable background) {}
    public void setPadding(int left, int top, int right, int bottom) {}
    public void setLayoutParams(ViewGroup.LayoutParams params) {}
    public ViewGroup.LayoutParams getLayoutParams() { return new ViewGroup.LayoutParams(0, 0); }
    public void setOnClickListener(OnClickListener l) {}
    public void setOnLongClickListener(OnLongClickListener l) {}
    public void setOnTouchListener(OnTouchListener l) {}
    public void setOnFocusChangeListener(OnFocusChangeListener l) {}
    public boolean performClick() { return false; }
    public void invalidate() {}
    public void requestLayout() {}
    public void setMinimumHeight(int minHeight) {}
    public void setMinimumWidth(int minWidth) {}
    public int getMeasuredWidth() { return 0; }
    public int getMeasuredHeight() { return 0; }
    public void measure(int widthMeasureSpec, int heightMeasureSpec) {}
    public void layout(int l, int t, int r, int b) {}
    public <T extends View> T findViewById(int id) { return null; }
    public void bringToFront() {}
    public void setTranslationY(float translationY) {}
    public void setTranslationX(float translationX) {}
    public void setScaleX(float scaleX) {}
    public void setScaleY(float scaleY) {}
    public void setRotation(float rotation) {}
    public void setElevation(float elevation) {}
    public void setTextAlignment(int textAlignment) {}
    public void setContentDescription(CharSequence contentDescription) {}
    public void announceForAccessibility(CharSequence text) {}

    public interface OnClickListener { void onClick(View v); }
    public interface OnLongClickListener { boolean onLongClick(View v); }
    public interface OnTouchListener { boolean onTouch(View v, MotionEvent event); }
    public interface OnFocusChangeListener { void onFocusChange(View v, boolean hasFocus); }

    public static class MeasureSpec {
        public static final int UNSPECIFIED = 0;
        public static final int EXACTLY = 1 << 30;
        public static final int AT_MOST = 2 << 30;
        public static int makeMeasureSpec(int size, int mode) { return size | mode; }
        public static int getMode(int measureSpec) { return measureSpec & (3 << 30); }
        public static int getSize(int measureSpec) { return measureSpec & ~(3 << 30); }
    }
}
