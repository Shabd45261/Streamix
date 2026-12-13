import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tokens.dart';

/// Legacy alias kept for existing imports.
const expressiveShapes = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.card)));

/// Shape scale. Segmented groups use 20dp outer / 4dp inner corners with a
/// 2dp gap; selecting a row animates it to fully rounded.
abstract final class StreamixShapes {
  static const card = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.card)));
  static const poster = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.poster)));
  static const thumb = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.thumb)));
  static const sheet = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet)));
  static const dialog = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.card)));
  static const pill = StadiumBorder();
  static const chip = StadiumBorder();

  /// Corner radii for a row at [index] of [count] stacked vertically: the
  /// outer ends of the group and the selected row are fully rounded, the rows
  /// between them keep [Radii.inner] corners.
  static BorderRadius segmentedRadius(int index, int count, {bool selected = false}) {
    final top = index == 0 || selected ? Radii.group : Radii.inner;
    final bottom = index == count - 1 || selected ? Radii.group : Radii.inner;
    return BorderRadius.vertical(top: Radius.circular(top), bottom: Radius.circular(bottom));
  }

  /// Corner radii for a segment at [index] of [count] laid out horizontally.
  static BorderRadius segmentedRowRadius(int index, int count) => BorderRadius.horizontal(
        left: Radius.circular(index == 0 ? Radii.group : Radii.inner),
        right: Radius.circular(index == count - 1 ? Radii.group : Radii.inner),
      );

  /// Corners for a row at [index] of [count] stacked vertically.
  static ShapeBorder segmented(int index, int count, {bool selected = false}) =>
      RoundedRectangleBorder(borderRadius: segmentedRadius(index, count, selected: selected));

  /// Corners for a segment at [index] of [count] laid out horizontally.
  static ShapeBorder segmentedRow(int index, int count) =>
      RoundedRectangleBorder(borderRadius: segmentedRowRadius(index, count));
}

/// A normalized polygon (points are 0..1 of the box) with rounded corners.
/// This is Flutter's stand-in for Compose's MaterialShapes: regular polygons,
/// cookie/star shapes and anything else can be expressed as points.
@immutable
class ExpressivePolygon {
  final String id;
  final List<Offset> points;
  final double corner;

  const ExpressivePolygon(this.id, this.points, {this.corner = .12});

  /// A polygon with [sides] vertices alternating between the rim and
  /// [innerRadius] of it, centred in the box.
  static List<Offset> regular(int sides, {double innerRadius = .8, double phase = -.5}) {
    final out = <Offset>[];
    for (var i = 0; i < sides; i++) {
      final r = i.isEven ? .5 : .5 * innerRadius;
      final a = phase * math.pi * 2 / sides + i * 2 * math.pi / sides;
      out.add(Offset(.5 + math.cos(a) * r, .5 + math.sin(a) * r));
    }
    return out;
  }

  /// A star: [points] spikes alternating outer rim and [inner] radius.
  static List<Offset> star(int points, {double inner = .65, double phase = -.5}) {
    final out = <Offset>[];
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? .5 : .5 * inner;
      final a = phase * math.pi / points + i * math.pi / points;
      out.add(Offset(.5 + math.cos(a) * r, .5 + math.sin(a) * r));
    }
    return out;
  }

  /// Evenly samples [count] points along the closed outline [pts].
  static List<Offset> resample(List<Offset> pts, int count) {
    if (pts.isEmpty || count <= 0) return const [];
    if (pts.length == count) return List.of(pts);
    final lengths = <double>[];
    var total = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final d = (pts[(i + 1) % pts.length] - pts[i]).distance;
      lengths.add(d);
      total += d;
    }
    if (total == 0) return List.filled(count, pts.first);
    final out = <Offset>[];
    var seg = 0;
    var walked = 0.0;
    for (var i = 0; i < count; i++) {
      final target = total * i / count;
      while (seg < lengths.length - 1 && walked + lengths[seg] < target) {
        walked += lengths[seg];
        seg++;
      }
      final t = lengths[seg] == 0 ? 0.0 : (target - walked) / lengths[seg];
      out.add(Offset.lerp(pts[seg], pts[(seg + 1) % pts.length], t)!);
    }
    return out;
  }

  Path path(Size size) {
    final pts = [for (final p in points) Offset(p.dx * size.width, p.dy * size.height)];
    final path = Path();
    final n = pts.length;
    if (n < 3) return path..addOval(Offset.zero & size);
    final radius = corner * math.min(size.width, size.height);
    for (var i = 0; i < n; i++) {
      final prev = pts[(i - 1 + n) % n];
      final cur = pts[i];
      final next = pts[(i + 1) % n];
      final toPrev = prev - cur;
      final toNext = next - cur;
      final dPrev = toPrev.distance;
      final dNext = toNext.distance;
      if (dPrev == 0 || dNext == 0) continue;
      final r = math.min(radius, math.min(dPrev, dNext) / 2);
      final a = cur + toPrev / dPrev * r;
      final b = cur + toNext / dNext * r;
      if (i == 0 && path.getBounds().isEmpty) {
        path.moveTo(a.dx, a.dy);
      } else {
        path.lineTo(a.dx, a.dy);
      }
      path.quadraticBezierTo(cur.dx, cur.dy, b.dx, b.dy);
    }
    path.close();
    return path;
  }
}

/// Named expressive shapes used for spinners, rank badges, empty states and
/// the "shape shift" dock indicator.
abstract final class ExpressiveShapes {
  static final cookie9 = ExpressivePolygon('cookie9', ExpressivePolygon.regular(9, innerRadius: .86, phase: .12), corner: .16);
  static final cookie6 = ExpressivePolygon('cookie6', ExpressivePolygon.regular(6, innerRadius: .9, phase: .3), corner: .15);
  static final cookie12 = ExpressivePolygon('cookie12', ExpressivePolygon.regular(12, innerRadius: .9), corner: .15);
  static final sunny = ExpressivePolygon('sunny', ExpressivePolygon.star(10, inner: .72), corner: .10);
  static final clover4 = ExpressivePolygon('clover4', ExpressivePolygon.star(4, inner: .55), corner: .30);
  static final flower = ExpressivePolygon('flower', ExpressivePolygon.star(6, inner: .60), corner: .22);
  static final softBurst = ExpressivePolygon('softBurst', ExpressivePolygon.star(12, inner: .78), corner: .12);
  static final gem = ExpressivePolygon(
    'gem',
    const [Offset(.5, 0), Offset(1, .38), Offset(.8, 1), Offset(.2, 1), Offset(0, .38)],
    corner: .18,
  );
  static final pentagon = ExpressivePolygon('pentagon', ExpressivePolygon.regular(5, innerRadius: 1), corner: .14);

  static final all = [cookie9, cookie6, cookie12, sunny, clover4, flower, softBurst, gem, pentagon];
}

/// A [ShapeBorder] around one [ExpressivePolygon].
class PolygonShape extends ShapeBorder {
  final ExpressivePolygon polygon;
  const PolygonShape(this.polygon);

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => polygon.path(rect.size).shift(rect.topLeft);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect.deflate(1), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => PolygonShape(polygon);
}

/// Interpolates between two polygons at [progress] (0 = from, 1 = to). Both
/// outlines are resampled to the same point count before lerping.
class MorphPolygonShape extends ShapeBorder {
  final ExpressivePolygon from;
  final ExpressivePolygon to;
  final double progress;

  const MorphPolygonShape({required this.from, required this.to, required this.progress});

  ExpressivePolygon get current {
    final t = progress.clamp(0.0, 1.0).toDouble();
    final n = math.max(from.points.length, to.points.length);
    final a = ExpressivePolygon.resample(from.points, n);
    final b = ExpressivePolygon.resample(to.points, n);
    return ExpressivePolygon(
      'morph',
      [for (var i = 0; i < n; i++) Offset.lerp(a[i], b[i], t)!],
      corner: from.corner + (to.corner - from.corner) * t,
    );
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => current.path(rect.size).shift(rect.topLeft);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect.deflate(1), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}
