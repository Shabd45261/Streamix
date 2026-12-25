package android.view;

public interface MenuItem {
    MenuItem setTitle(CharSequence title);
    MenuItem setTitle(int title);
    MenuItem setIcon(int iconRes);
    MenuItem setShowAsAction(int actionEnum);
    MenuItem setOnMenuItemClickListener(OnMenuItemClickListener menuItemClickListener);

    interface OnMenuItemClickListener { boolean onMenuItemClick(MenuItem item); }
}
