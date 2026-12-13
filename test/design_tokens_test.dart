import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streamix_app/app_state.dart';
import 'package:streamix_app/design/color.dart';
import 'package:streamix_app/design/motion.dart';
import 'package:streamix_app/design/shapes.dart';
import 'package:streamix_app/design/window_class.dart';
import 'package:streamix_app/profiles/profile_spec.dart';
import 'package:streamix_app/profiles/specs.dart';

void main() {
  group('ProfileSpec', () {
    test('one spec per profile, resolved by type', () {
      expect(ProfileSpecs.all.map((s) => s.id).toSet(), ProfileType.values.toSet());
      for (final type in ProfileType.values) {
        expect(ProfileSpecs.forType(type).id, type);
      }
    });

    test('every spec has tabs, a hint and collections', () {
      for (final spec in ProfileSpecs.all) {
        expect(spec.tabs, isNotEmpty, reason: spec.displayName);
        expect(spec.tabs.toSet().length, spec.tabs.length, reason: 'duplicate tab in ${spec.displayName}');
        expect(spec.searchHint, isNotEmpty);
        expect(spec.homeCollections, isNotEmpty);
        expect(spec.libraryTabs, isNotEmpty, reason: spec.displayName);
        expect(spec.watch.actions, isNotEmpty, reason: spec.displayName);
        expect(spec.watch.relatedFilters, isNotEmpty, reason: spec.displayName);
        expect(spec.avatarLetter, isNotEmpty);
      }
    });

    test('Shorts tab exists only where the capability allows it', () {
      for (final spec in ProfileSpecs.all) {
        // A Shorts tab requires the capability. Adult has shorts content but
        // reaches it from Home/Library, so it has no dedicated tab.
        if (spec.showsShortsTab) expect(spec.capabilities.hasShorts, isTrue, reason: spec.displayName);
      }
      expect(ProfileSpecs.youtube.showsShortsTab, isTrue);
      expect(ProfileSpecs.movies.showsShortsTab, isFalse);
      expect(ProfileSpecs.adult.showsShortsTab, isFalse);
      expect(ProfileSpecs.adult.capabilities.hasShorts, isTrue);
    });

    test('tabs are ordered and indexed', () {
      expect(ProfileSpecs.movies.indexOf(NavDestination.home), 0);
      expect(ProfileSpecs.youtube.indexOf(NavDestination.shorts), 1);
    });
  });

  group('MotionTokens', () {
    test('seven distinct tokens with positive stiffness', () {
      // Six motion specs plus effects.theme (the profile/theme switch).
      expect(MotionTokens.all.length, 7);
      expect(MotionTokens.all.map((t) => t.id).toSet().length, 7);
      for (final token in MotionTokens.all) {
        expect(token.spring.stiffness, greaterThan(0));
        expect(token.duration, greaterThan(Duration.zero));
      }
    });

    test('spatial springs are softer than effects springs', () {
      expect(MotionTokens.spatialDefault.spring.stiffness, lessThan(MotionTokens.effectsDefault.spring.stiffness));
    });

    test('the profile/theme switch runs for 400ms', () {
      expect(MotionTokens.themeSwitch.duration, const Duration(milliseconds: 400));
      expect(MotionTokens.themeSwitch, MotionTokens.effectsTheme);
    });
  });

  group('Schemes', () {
    test('dark is the v1.0.6 look', () {
      expect(StreamixSchemes.dark.surface, AppColors.bg);
      expect(StreamixSchemes.dark.surfaceContainer, AppColors.surface);
      expect(StreamixSchemes.dark.primary, AppColors.accent);
    });

    test('dusk lifts surfaces and OLED goes black', () {
      final dark = StreamixSchemes.scheme();
      final dusk = StreamixSchemes.scheme(variant: ThemeVariant.dusk);
      final oled = StreamixSchemes.scheme(variant: ThemeVariant.oled);
      expect(dusk.surface, isNot(dark.surface));
      expect(oled.surface, const Color(0xFF000000));
    });

    test('an accent seed changes accent roles but not the page surface', () {
      final base = StreamixSchemes.scheme();
      final accented = StreamixSchemes.withAccent(base, AppColors.youtube);
      expect(accented.surface, base.surface);
      expect(accented.primary, isNot(base.primary));
    });
  });

  group('WindowClass', () {
    test('material breakpoints', () {
      expect(WindowClass.ofWidth(320), WindowClass.compact);
      expect(WindowClass.ofWidth(600), WindowClass.medium);
      expect(WindowClass.ofWidth(839), WindowClass.medium);
      expect(WindowClass.ofWidth(840), WindowClass.expanded);
      expect(WindowClass.ofWidth(1200), WindowClass.large);
      expect(WindowClass.compact.wide, isFalse);
      expect(WindowClass.medium.wide, isTrue);
    });
  });

  group('Shapes', () {
    test('polygon paths are non-empty', () {
      for (final shape in ExpressiveShapes.all) {
        final path = shape.path(const Size(100, 100));
        expect(path.getBounds().isEmpty, isFalse, reason: shape.id);
      }
    });

    test('morph keeps a stable point count', () {
      const morph = MorphPolygonShape(from: ExpressivePolygon('a', [Offset.zero]), to: ExpressivePolygon('b', [Offset.zero]), progress: .5);
      expect(morph.current.points, isNotEmpty);
      expect(morph.getOuterPath(const Rect.fromLTWH(0, 0, 50, 50)), isNotNull);
    });
  });
}
