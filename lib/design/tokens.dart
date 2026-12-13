import 'package:flutter/widgets.dart';

/// Spacing scale used across the app. Widgets read these instead of
/// hard-coding numbers so the whole UI keeps one rhythm.
abstract final class Space {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  /// Horizontal page padding on phones.
  static const double page = 16;

  /// Gap between two sections of a page.
  static const double section = 12;

  static const EdgeInsets pagePadding = EdgeInsets.symmetric(horizontal: page);
  static const EdgeInsets cardPadding = EdgeInsets.all(l);
  static const EdgeInsets rowPadding = EdgeInsets.symmetric(horizontal: 14, vertical: 8);
}

/// Corner radii. Segmented groups use [inner] between rows and [group] at the
/// ends; a selected row morphs to [group] on both ends.
abstract final class Radii {
  static const double inner = 4;
  static const double poster = 20;
  static const double card = 28;
  static const double sheet = 28;
  static const double group = 20;
  static const double pill = 999;
  static const double thumb = 14;
}

/// Fixed sizes shared by the shell and the cards.
abstract final class Sizes {
  static const double touch = 48;
  static const double dockHeight = 60;
  static const double dockItem = 48;
  static const double avatar = 40;
  static const double icon = 24;
  static const double iconSmall = 18;
  static const double header = 72;
  static const double sheetMaxWidth = 640;
  static const double contentMaxWidth = 1200;
  static const double railCollapsed = 80;
  static const double railExtended = 240;
}
