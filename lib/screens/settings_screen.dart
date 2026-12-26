import 'dart:convert';
import 'dart:io';

import '../app_version.dart';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../design/color.dart';
import '../design/haptics.dart';
import '../design/tokens.dart';
import '../design/typography.dart';
import '../design/ui_settings.dart';
import '../profiles/profile_scope.dart';
import '../services/cloudstream_index.dart';
import '../services/diagnostics.dart';
import '../services/extension_manager.dart';
import '../services/provider_registry.dart';
import '../services/update_service.dart';
import '../widgets/primitives/primitives.dart';

/// The Settings hub: quick toggles on top, then a bento grid of category
/// tiles. Tiles can be long-pressed and dragged onto each other to reorder
/// (persisted in [UiSettings]), and each one morphs into its page through a
/// shared [Hero] bounds transition.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ui = context.watch<UiSettings>();
    final spec = ProfileScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final order = _orderedCategories(ui.settingsOrder);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, 120),
        children: [
          Text('Settings', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w900, color: scheme.onSurface)),
          const SizedBox(height: Space.xxs),
          Text('${spec.displayName} profile', style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: Space.l),
          const _QuickToggles(),
          const SizedBox(height: Space.l),
          LayoutBuilder(builder: (context, constraints) {
            const gap = Space.m;
            final half = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < order.length; i++)
                  _BentoSlot(
                    category: order[i],
                    width: order[i].wide ? constraints.maxWidth : half,
                    accent: _accentFor(scheme, order[i]),
                  ),
              ],
            );
          }),
          const SizedBox(height: Space.xxl),
          Center(
            child: Text(
              'Streamix • black & blue',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant.withValues(alpha: .6)),
            ),
          ),
        ],
      ),
    );
  }

  /// The saved order first, then any category it does not mention (new ones
  /// appear at the end instead of vanishing).
  static List<_SettingsCategory> _orderedCategories(List<String> saved) {
    final out = <_SettingsCategory>[];
    for (final id in saved) {
      final category = _SettingsCategory.values.where((c) => c.id == id).firstOrNull;
      if (category != null && !out.contains(category)) out.add(category);
    }
    for (final category in _SettingsCategory.values) {
      if (!out.contains(category)) out.add(category);
    }
    return out;
  }

  /// A per-category accent derived from the scheme (never a raw colour): the
  /// primary hue rotated a little per category so the bento reads as a family.
  static Color _accentFor(ColorScheme scheme, _SettingsCategory category) {
    final hsl = HSLColor.fromColor(scheme.primary);
    final hue = (hsl.hue + category.index * 22) % 360;
    return hsl.withHue(hue).withSaturation(hsl.saturation.clamp(.45, .9)).toColor();
  }
}

// ---------------------------------------------------------------- quick toggles

class _QuickToggles extends StatelessWidget {
  const _QuickToggles();

  @override
  Widget build(BuildContext context) {
    final ui = context.watch<UiSettings>();
    final calm = ui.calm(MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    return Wrap(spacing: Space.s, runSpacing: Space.s, children: [
      ToggleChip(
        label: 'Calm mode',
        icon: Icons.self_improvement_rounded,
        selected: calm,
        onTap: () => ui.setCalm(!calm),
      ),
      ToggleChip(
        label: 'Haptics',
        icon: Icons.vibration_rounded,
        selected: ui.haptics,
        onTap: () => ui.setHaptics(!ui.haptics),
      ),
      ToggleChip(
        label: switch (ui.themeVariant) {
          ThemeVariant.dark => 'Dark theme',
          ThemeVariant.dusk => 'Dusk theme',
          ThemeVariant.oled => 'OLED theme',
        },
        icon: Icons.dark_mode_outlined,
        selected: ui.themeVariant != ThemeVariant.dark,
        onTap: () {
          final next = ThemeVariant.values[(ui.themeVariant.index + 1) % ThemeVariant.values.length];
          ui.setThemeVariant(next);
        },
      ),
    ]);
  }
}

// ---------------------------------------------------------------- categories

enum _SettingsCategory { appearance, profiles, playback, storage, extensions, about }

extension on _SettingsCategory {
  String get id => name;

  String get title => switch (this) {
        _SettingsCategory.appearance => 'Appearance',
        _SettingsCategory.profiles => 'Profiles',
        _SettingsCategory.playback => 'Playback',
        _SettingsCategory.storage => 'Storage',
        _SettingsCategory.extensions => 'Extensions',
        _SettingsCategory.about => 'About',
      };

  String get summary => switch (this) {
        _SettingsCategory.appearance => 'Theme, font, motion',
        _SettingsCategory.profiles => 'Visibility in the switcher',
        _SettingsCategory.playback => 'History and resume',
        _SettingsCategory.storage => 'Caches and history',
        _SettingsCategory.extensions => 'CloudStream providers',
        _SettingsCategory.about => 'Version and sources',
      };

  IconData get icon => switch (this) {
        _SettingsCategory.appearance => Icons.palette_outlined,
        _SettingsCategory.profiles => Icons.people_outline_rounded,
        _SettingsCategory.playback => Icons.play_circle_outline_rounded,
        _SettingsCategory.storage => Icons.storage_outlined,
        _SettingsCategory.extensions => Icons.extension_outlined,
        _SettingsCategory.about => Icons.info_outline_rounded,
      };

  /// Full-width tiles are the ones with the most controls.
  bool get wide => this == _SettingsCategory.appearance || this == _SettingsCategory.extensions;
}

// ---------------------------------------------------------------- bento slot

class _BentoSlot extends StatelessWidget {
  final _SettingsCategory category;
  final double width;
  final Color accent;

  const _BentoSlot({required this.category, required this.width, required this.accent});

  String get _heroTag => 'settings-${category.id}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ui = context.read<UiSettings>();
    final visual = _BentoVisual(category: category, accent: accent);

    final tile = Hero(
      tag: _heroTag,
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(Radius.circular(Radii.card)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Haptics.selection();
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => _SettingsCategoryPage(category: category, accent: accent, heroTag: _heroTag)));
          },
          child: SizedBox(width: width, child: visual),
        ),
      ),
    );

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != category.id,
      onAcceptWithDetails: (details) {
        final current = SettingsScreen._orderedCategories(ui.settingsOrder).map((c) => c.id).toList();
        final from = current.indexOf(details.data);
        final to = current.indexOf(category.id);
        if (from < 0 || to < 0) return;
        final moved = current.removeAt(from);
        current.insert(to, moved);
        Haptics.selection();
        ui.setSettingsOrder(current);
      },
      builder: (context, candidate, rejected) => LongPressDraggable<String>(
        data: category.id,
        hapticFeedbackOnStart: true,
        feedback: Material(
          color: Colors.transparent,
          child: SizedBox(width: width, child: Opacity(opacity: .92, child: _BentoVisual(category: category, accent: accent))),
        ),
        childWhenDragging: Opacity(opacity: .3, child: tile),
        child: tile,
      ),
    );
  }
}

class _BentoVisual extends StatelessWidget {
  final _SettingsCategory category;
  final Color accent;

  const _BentoVisual({required this.category, required this.accent});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(Space.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: Sizes.avatar,
              height: Sizes.avatar,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .16),
                borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
              ),
              child: Icon(category.icon, size: Sizes.icon, color: accent),
            ),
            const Spacer(),
            Icon(Icons.drag_indicator_rounded, size: Sizes.iconSmall, color: scheme.onSurfaceVariant.withValues(alpha: .5)),
          ]),
          SizedBox(height: category.wide ? Space.m : Space.l),
          Text(category.title, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: scheme.onSurface)),
          const SizedBox(height: Space.xxs),
          Text(
            category.summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- category page

class _SettingsCategoryPage extends StatelessWidget {
  final _SettingsCategory category;
  final Color accent;
  final String heroTag;

  const _SettingsCategoryPage({required this.category, required this.accent, required this.heroTag});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(category.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.xxxl),
        children: [
          Hero(
            tag: heroTag,
            child: Material(
              color: scheme.surfaceContainer,
              borderRadius: const BorderRadius.all(Radius.circular(Radii.card)),
              child: Padding(
                padding: const EdgeInsets.all(Space.l),
                child: Row(children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .16),
                      borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
                    ),
                    child: Icon(category.icon, color: accent),
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(category.title, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                      Text(category.summary, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: Space.l),
          switch (category) {
            _SettingsCategory.appearance => const _AppearanceSection(),
            _SettingsCategory.profiles => const _ProfilesSection(),
            _SettingsCategory.playback => const _PlaybackSection(),
            _SettingsCategory.storage => const _StorageSection(),
            _SettingsCategory.extensions => const _ExtensionsSection(),
            _SettingsCategory.about => const _AboutSection(),
          },
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- sections

/// Card wrapper shared by every section on a category page.
class _SectionCard extends StatelessWidget {
  final String? title;
  final Widget child;

  const _SectionCard({this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(Radius.circular(Radii.card)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null) ...[
                Text(title!, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: scheme.onSurface)),
                const SizedBox(height: Space.m),
              ],
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _AppearanceSection extends StatelessWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context) {
    final ui = context.watch<UiSettings>();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(children: [
      _SectionCard(
        title: 'Theme',
        child: SegmentedGroup<ThemeVariant>(
          semanticsLabel: 'Theme variant',
          value: ui.themeVariant,
          onChanged: ui.setThemeVariant,
          items: const [
            SegmentedItem(value: ThemeVariant.dark, label: 'Dark', icon: Icons.dark_mode_outlined),
            SegmentedItem(value: ThemeVariant.dusk, label: 'Dusk', icon: Icons.brightness_4_outlined),
            SegmentedItem(value: ThemeVariant.oled, label: 'OLED', icon: Icons.contrast_rounded),
          ],
        ),
      ),
      _SectionCard(
        title: 'Text size',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Slider(
                value: ui.fontScale,
                min: StreamixType.minScale,
                max: StreamixType.maxScale,
                divisions: 11,
                label: '${(ui.fontScale * 100).round()}%',
                onChanged: ui.setFontScale,
              ),
            ),
            SizedBox(
              width: 48,
              child: Text('${(ui.fontScale * 100).round()}%', textAlign: TextAlign.end, style: text.labelLarge),
            ),
          ]),
          Text(
            'The quick brown fox jumps over the lazy dog',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(fontSize: 14 * ui.fontScale, color: scheme.onSurfaceVariant),
          ),
        ]),
      ),
      _SectionCard(
        title: 'Font',
        child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
          for (final family in StreamixType.families.entries)
            ToggleChip(
              label: family.value,
              selected: ui.fontFamily == family.key,
              onTap: () => ui.setFontFamily(family.key),
            ),
        ]),
      ),
      _SectionCard(
        title: 'Dock',
        child: SegmentedGroup<DockStyle>(
          semanticsLabel: 'Dock style',
          value: ui.dockStyle,
          onChanged: ui.setDockStyle,
          items: [
            for (final style in DockStyle.values)
              SegmentedItem(value: style, label: style.label),
          ],
        ),
      ),
      _SectionCard(
        title: 'Motion & feedback',
        child: Column(children: [
          _SwitchRow(
            title: 'Calm mode',
            subtitle: 'Shorten or skip expressive motion',
            value: ui.calm(MediaQuery.maybeOf(context)?.disableAnimations ?? false),
            onChanged: ui.setCalm,
          ),
          _SwitchRow(
            title: 'Haptics',
            subtitle: 'Vibrate on selections and presses',
            value: ui.haptics,
            onChanged: ui.setHaptics,
          ),
        ]),
      ),
    ]);
  }
}

class _ProfilesSection extends StatelessWidget {
  const _ProfilesSection();

  Future<void> _setPin(BuildContext context, {required bool change}) async {
    final app = context.read<AppState>();
    final pin = TextEditingController();
    final confirm = TextEditingController();
    final current = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
        void submit() {
          final next = pin.text.trim();
          if (change && !app.verifyPin(current.text.trim())) { setState(() => error = 'Current PIN is incorrect.'); return; }
          if (!RegExp(r'^\d{4}$').hasMatch(next)) { setState(() => error = 'Use a 4-digit PIN.'); return; }
          if (next != confirm.text.trim()) { setState(() => error = 'PINs do not match.'); return; }
          Navigator.pop(ctx, true);
        }
        return AlertDialog(
          title: Text(change ? 'Change Adult PIN' : 'Set Adult PIN'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (change) TextField(controller: current, autofocus: true, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'Current PIN', counterText: '')),
            TextField(controller: pin, autofocus: !change, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'New 4-digit PIN', counterText: '')),
            const SizedBox(height: 8),
            TextField(controller: confirm, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'Confirm PIN', counterText: ''), onSubmitted: (_) => submit()),
            if (error != null) ...[const SizedBox(height: 8), Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12))],
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: submit, child: const Text('Save PIN')),
          ],
        );
      }),
    );
    if (ok != true) return;
    await app.setPin(pin.text.trim());
    app.unlockAdult();
    if (context.mounted) showAppMessage(context, change ? 'Adult PIN updated.' : 'Adult PIN set.', tone: AppMessageTone.success);
  }

  Future<void> _removePin(BuildContext context) async {
    final app = context.read<AppState>();
    final current = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setState) => AlertDialog(
        title: const Text('Remove Adult PIN?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('The Adult profile will no longer require a PIN on this device.'),
          const SizedBox(height: 10),
          TextField(controller: current, autofocus: true, obscureText: true, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'Current PIN', counterText: '')),
          if (error != null) ...[const SizedBox(height: 8), Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12))],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (!app.verifyPin(current.text.trim())) { setState(() => error = 'Current PIN is incorrect.'); return; }
            Navigator.pop(ctx, true);
          }, child: const Text('Remove')),
        ],
      )),
    );
    if (ok != true) return;
    await app.clearPin();
    if (context.mounted) showAppMessage(context, 'Adult PIN removed.', tone: AppMessageTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    return _SectionCard(
      title: 'Profile visibility',
      child: Column(children: [
        for (final p in ProfileType.values)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: CircleAvatar(
              radius: 15,
              backgroundColor: scheme.surfaceContainerHighest,
              child: Text(p.letter, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
            title: Text(p.label, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
              app.hidden[p] == true ? 'Hidden from the switcher' : 'Visible in the switcher',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
            value: app.hidden[p] != true,
            onChanged: (visible) => app.setHidden(p, !visible),
          ),
        const Divider(height: 20),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(app.hasPin ? Icons.lock_rounded : Icons.lock_open_rounded),
          title: Text(app.hasPin ? 'Adult PIN is set' : 'Set Adult PIN', style: const TextStyle(fontSize: 14)),
          subtitle: Text(app.hasPin ? 'The Adult profile requires a 4-digit PIN on this device.' : 'Protect the Adult profile with a 4-digit PIN on this device.', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
          trailing: Wrap(spacing: 4, children: [
            if (app.hasPin) TextButton(onPressed: () => _setPin(context, change: true), child: const Text('Change')),
            if (app.hasPin) TextButton(onPressed: () => _removePin(context), child: const Text('Remove')),
            if (!app.hasPin) FilledButton.tonal(onPressed: () => _setPin(context, change: false), child: const Text('Set PIN')),
          ]),
        ),
        if (app.hasPin)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_clock_outlined),
            title: const Text('Lock Adult profile now', style: TextStyle(fontSize: 14)),
            subtitle: Text('Require the PIN before opening Adult again.', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
            onTap: () {
              app.lockAdult();
              showAppMessage(context, 'Adult profile locked.', tone: AppMessageTone.success);
            },
          ),
      ]),
    );
  }
}

class _PlaybackSection extends StatelessWidget {
  const _PlaybackSection();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final ui = context.watch<UiSettings>();
    final scheme = Theme.of(context).colorScheme;
    final note = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    return Column(children: [
      _SectionCard(
        title: 'Playback',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _SwitchRow(
            title: 'Autoplay next',
            subtitle: 'Automatically play the next episode or up-next suggestion.',
            value: ui.autoplay,
            onChanged: (v) => ui.setAutoplay(v),
          ),
          _SwitchRow(
            title: 'Ask before resuming',
            subtitle: ui.askResume ? 'Show a resume prompt when saved progress exists.' : 'Resume automatically when progress exists.',
            value: ui.askResume,
            onChanged: (v) => ui.setAskResume(v),
          ),
          const SizedBox(height: 8),
          Text('Default speed: ${ui.defaultSpeed.toStringAsFixed(ui.defaultSpeed % 1 == 0 ? 1 : 2)}x', style: note),
          Slider(
            value: ui.defaultSpeed,
            min: 0.5,
            max: 2.0,
            divisions: 6,
            label: '${ui.defaultSpeed.toStringAsFixed(ui.defaultSpeed % 1 == 0 ? 1 : 2)}x',
            onChanged: (v) => ui.setDefaultSpeed(v),
          ),
          Text('Seek step: ${ui.seekSeconds} seconds', style: note),
          Slider(
            value: ui.seekSeconds.toDouble(),
            min: 5,
            max: 30,
            divisions: 5,
            label: '${ui.seekSeconds}s',
            onChanged: (v) => ui.setSeekSeconds(v.round()),
          ),
        ]),
      ),
      _SectionCard(
        title: 'Watch history',
        child: Column(children: [
          _SwitchRow(
            title: 'Pause history',
            subtitle: app.historyPaused ? 'New videos are not being recorded' : 'Videos you watch are recorded',
            value: app.historyPaused,
            onChanged: (v) => app.setHistoryPaused(v),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.delete_sweep_outlined),
            title: const Text('Clear watch history', style: TextStyle(fontSize: 14)),
            subtitle: Text('${app.history.length} entries', style: note),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _confirmClearHistory(context),
          ),
        ]),
      ),
    ]);
  }
}

/// Asks before wiping history + Continue Watching progress for the active
/// profile, then reports the outcome.
Future<void> _confirmClearHistory(BuildContext context) async {
  final app = context.read<AppState>();
  final count = app.history.length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Clear watch history?'),
      content: Text(
        count == 0
            ? 'This removes your Continue Watching progress for ${app.profile.label}.'
            : 'This removes $count history ${count == 1 ? 'entry' : 'entries'} and all Continue Watching progress for ${app.profile.label}. This cannot be undone.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await app.clearHistory();
    if (context.mounted) showAppMessage(context, 'Watch history cleared.', tone: AppMessageTone.success);
  } catch (e) {
    if (context.mounted) showAppMessage(context, 'Could not clear history: $e', tone: AppMessageTone.error);
  }
}

/// Asks before uninstalling an extension, then reports the outcome.
Future<void> _confirmUninstall(
  BuildContext context,
  ExtensionManager manager,
  String internalName,
  String name,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Uninstall extension?'),
      content: Text('$name will be removed from this device. You can install it again from its repository.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Uninstall')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await manager.uninstall(internalName);
    if (context.mounted) showAppMessage(context, '$name uninstalled.', tone: AppMessageTone.success);
  } catch (e) {
    if (context.mounted) showAppMessage(context, 'Could not uninstall $name: $e', tone: AppMessageTone.error);
  }
}

class _StorageSection extends StatefulWidget {
  const _StorageSection();

  @override
  State<_StorageSection> createState() => _StorageSectionState();
}

class _StorageSectionState extends State<_StorageSection> {
  int _imageBytes = 0;
  int _feedBytes = 0;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final image = PaintingBinding.instance.imageCache.currentSizeBytes;
    var feed = 0;
    try {
      final sp = await SharedPreferences.getInstance();
      feed = utf8.encode(sp.getString('yt_home_cache') ?? '').length;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _imageBytes = image;
      _feedBytes = feed;
    });
  }

  static String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _runClear(Future<void> Function() task, String done) async {
    if (_clearing) return;
    setState(() => _clearing = true);
    try {
      await task();
      await _measure();
      if (mounted) showAppMessage(context, done, tone: AppMessageTone.success);
    } catch (e) {
      if (mounted) showAppMessage(context, 'Could not clear: $e', tone: AppMessageTone.error);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _clearImage() => _runClear(() async {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      }, 'Image cache cleared.');

  Future<void> _clearFeed() => _runClear(() async {
        final sp = await SharedPreferences.getInstance();
        await sp.remove('yt_home_cache');
      }, 'YouTube home cache cleared.');

  Future<void> _clearAll() => _runClear(() async {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        final sp = await SharedPreferences.getInstance();
        await sp.remove('yt_home_cache');
      }, 'Caches cleared.');

  Future<void> _exportBackup() async {
    final app = context.read<AppState>();
    try {
      final json = const JsonEncoder.withIndent('  ').convert(app.exportUserData());
      final dir = await getApplicationDocumentsDirectory();
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final name = 'streamix-backup-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}.json';
      final out = Directory('${dir.path}${Platform.pathSeparator}Streamix');
      if (!await out.exists()) await out.create(recursive: true);
      final file = File('${out.path}${Platform.pathSeparator}$name');
      await file.writeAsString(json, flush: true);
      await Clipboard.setData(ClipboardData(text: file.path));
      if (mounted) showAppMessage(context, 'Backup saved to ${file.path} (path copied).', tone: AppMessageTone.success);
    } catch (e) {
      if (mounted) showAppMessage(context, 'Could not export backup: $e', tone: AppMessageTone.error);
    }
  }

  Future<void> _importBackup() async {
    final app = context.read<AppState>();
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import backup'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Paste a Streamix backup JSON, or a file path to a backup .json. This imports profile data on this device.'),
          const SizedBox(height: 10),
          TextField(controller: controller, maxLines: 6, decoration: const InputDecoration(hintText: '{"schema":1,...} or C:\\path\\backup.json')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      var raw = controller.text.trim();
      if (raw.isEmpty) throw const FormatException('Nothing to import.');
      final maybeFile = File(raw);
      if (await maybeFile.exists()) raw = await maybeFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('Backup JSON must be an object.');
      final msg = await app.importUserData(decoded.cast<String, dynamic>());
      if (mounted) showAppMessage(context, msg, tone: AppMessageTone.success);
    } catch (e) {
      if (mounted) showAppMessage(context, 'Could not import backup: $e', tone: AppMessageTone.error);
    }
  }

  Future<void> _confirmClear(String title, String body, Future<void> Function() action, String done) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok != true) return;
    await _runClear(action, done);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final total = _imageBytes + _feedBytes;
    final subtitle = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    final p = app.profile.label;
    return Column(children: [
      _SectionCard(
        title: 'Caches',
        child: Column(children: [
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.image_outlined), title: const Text('Clear image cache', style: TextStyle(fontSize: 14)), subtitle: Text('Posters and thumbnails - ${_size(_imageBytes)}', style: subtitle), trailing: _clearing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right), onTap: _clearing ? null : _clearImage),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.home_outlined), title: const Text('Clear YouTube home cache', style: TextStyle(fontSize: 14)), subtitle: Text('Saved feed and shorts - ${_size(_feedBytes)}', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : _clearFeed),
          const SizedBox(height: Space.s),
          Row(children: [Expanded(child: Text('About ${_size(total)} cached', style: subtitle)), TextButton.icon(onPressed: _clearing ? null : _clearAll, icon: const Icon(Icons.cleaning_services_outlined), label: const Text('Clear all caches'))]),
        ]),
      ),
      _SectionCard(
        title: 'Profile data ($p)',
        child: Column(children: [
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.history), title: const Text('Clear watch history', style: TextStyle(fontSize: 14)), subtitle: Text('${app.history.length} entries', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : () => _confirmClearHistory(context)),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.play_circle_outline_rounded), title: const Text('Clear Continue Watching', style: TextStyle(fontSize: 14)), subtitle: Text('${app.progress.length} items', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : () => _confirmClear('Clear Continue Watching?', 'This removes in-progress playback for $p.', () async { await app.clearProgress(); }, 'Continue Watching cleared.')),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.search_off_rounded), title: const Text('Clear search history', style: TextStyle(fontSize: 14)), subtitle: Text('${app.recentSearches.length} searches', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : () => _confirmClear('Clear search history?', 'This removes recent searches for $p.', () async { await app.clearRecentSearches(); }, 'Search history cleared.')),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.bookmark_remove_outlined), title: const Text('Clear Library (watchlist)', style: TextStyle(fontSize: 14)), subtitle: Text('${app.watchlist.length} saved items', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : () => _confirmClear('Clear Library?', 'This removes saved Library items for $p.', () async { await app.clearWatchlist(); }, 'Library cleared.')),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.favorite_border_rounded), title: const Text('Clear liked items', style: TextStyle(fontSize: 14)), subtitle: Text('${app.liked.length} liked items', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : () => _confirmClear('Clear liked items?', 'This removes liked items for $p.', () async { await app.clearLiked(); }, 'Liked items cleared.')),
        ]),
      ),
      _SectionCard(
        title: 'Backup',
        child: Column(children: [
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.upload_file_outlined), title: const Text('Export backup', style: TextStyle(fontSize: 14)), subtitle: Text('Save history, Library, Liked, progress, collections and local data as JSON.', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : _exportBackup),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.download_for_offline_outlined), title: const Text('Import backup', style: TextStyle(fontSize: 14)), subtitle: Text('Restore from a previously exported Streamix backup JSON.', style: subtitle), trailing: const Icon(Icons.chevron_right), onTap: _clearing ? null : _importBackup),
        ]),
      ),
    ]);
  }
}

class _ExtensionsSection extends StatefulWidget {
  const _ExtensionsSection();

  @override
  State<_ExtensionsSection> createState() => _ExtensionsSectionState();
}

class _ExtensionsSectionState extends State<_ExtensionsSection> {
  final _manager = ExtensionManager.instance;
  final _repoField = TextEditingController();
  bool _busy = false;
  String? _pending;
  List<IndexedRepo> _index = const [];
  bool _indexLoading = false;
  int? _cacheBytes;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    _manager.load();
    _refreshCache();
    // Make sure already-installed, enabled extensions are actually running so
    // the "Runtime providers" card below reflects the live state (and picks up
    // installs done while Settings was open).
    ProviderRegistry.instance.ensureLoaded().catchError((Object _) {});
    _loadIndex();
  }

  Future<void> _refreshCache() async {
    final bytes = await _manager.runtimeCacheBytes();
    if (mounted) setState(() => _cacheBytes = bytes);
  }

  Future<void> _clearCache() async {
    if (_clearingCache) return;
    setState(() => _clearingCache = true);
    try {
      final freed = await _manager.clearRuntimeCache();
      if (!mounted) return;
      setState(() {
        _clearingCache = false;
        _cacheBytes = 0;
      });
      showAppMessage(
        context,
        freed == 0 ? 'Runtime cache was already empty.' : 'Cleared ${_formatBytes(freed)} of runtime cache.',
        tone: AppMessageTone.success,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _clearingCache = false);
      showAppMessage(context, 'Could not clear the runtime cache: $e', tone: AppMessageTone.error);
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _loadIndex() async {
    setState(() => _indexLoading = true);
    final list = await CloudstreamIndex.load();
    if (!mounted) return;
    setState(() {
      _index = list;
      _indexLoading = false;
    });
  }

  Future<void> _addOne(IndexedRepo repo) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await _manager.addRepo(repo.url);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      showAppMessage(context, '${repo.name} added.', tone: AppMessageTone.success);
    } else {
      showAppMessage(context, _manager.error ?? 'Could not add ${repo.name}.', tone: AppMessageTone.error);
    }
  }

  Future<void> _addAll(List<IndexedRepo> list) async {
    setState(() => _busy = true);
    final added = await _manager.addRepos(list.map((e) => e.url));
    if (!mounted) return;
    setState(() => _busy = false);
    showAppMessage(
      context,
      added == 0 ? 'Everything is already added.' : '$added repositories added.',
      tone: added == 0 ? AppMessageTone.neutral : AppMessageTone.success,
    );
  }

  @override
  void dispose() {
    _repoField.dispose();
    super.dispose();
  }

  Future<void> _addRepo() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await _manager.addRepo(_repoField.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _repoField.clear();
      showAppMessage(context, 'Repository added.', tone: AppMessageTone.success);
    } else {
      final error = _manager.error;
      if (error != null) showAppMessage(context, error, tone: AppMessageTone.error);
    }
  }

  Future<void> _install(ExtensionPlugin plugin) async {
    if (_pending != null) return;
    setState(() {
      _busy = true;
      _pending = 'install:${plugin.internalName}';
    });
    final ok = await _manager.install(plugin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _pending = null;
    });
    final notice = _manager.notice;
    final text = ok
        ? '${plugin.name} downloaded.${notice != null ? ' $notice' : ''}'
        : (_manager.error ?? 'Download failed.');
    showAppMessage(
      context,
      text,
      tone: ok ? (notice == null ? AppMessageTone.success : AppMessageTone.neutral) : AppMessageTone.error,
    );
  }

  Future<void> _toggleEnabled(InstalledExtension ext, bool value) async {
    try {
      await _manager.setEnabled(ext.internalName, value);
    } catch (e) {
      if (mounted) showAppMessage(context, 'Could not update ${ext.name}: $e', tone: AppMessageTone.error);
    }
  }

  /// Removes a repository together with its downloaded extensions, exactly
  /// like CloudStream, after a confirmation.
  Future<void> _removeRepo(ExtensionRepo repo) async {
    final owned = _manager.installed.where((e) => e.repoUrl == repo.url).length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove repository?'),
        content: Text(
          '${repo.name.isEmpty ? repo.url : repo.name} will be removed'
          '${owned > 0 ? ' and its $owned downloaded extension${owned == 1 ? '' : 's'} deleted' : ''}.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true) return;
    if (_filterRepo == repo.url) _filterRepo = null;
    if (mounted) setState(() => _busy = true);
    try {
      await _manager.removeRepo(repo.url);
      if (mounted) showAppMessage(context, 'Repository removed.', tone: AppMessageTone.success);
    } catch (e) {
      if (mounted) showAppMessage(context, 'Could not remove repository: $e', tone: AppMessageTone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateAll() async {
    setState(() => _busy = true);
    final count = await _manager.updateAll();
    if (!mounted) return;
    setState(() => _busy = false);
    showAppMessage(
      context,
      count == 0 ? 'Nothing to update.' : '$count extension${count == 1 ? '' : 's'} updated.',
      tone: count == 0 ? AppMessageTone.neutral : AppMessageTone.success,
    );
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) showAppMessage(context, 'Could not open the link.', tone: AppMessageTone.error);
    } catch (e) {
      if (mounted) showAppMessage(context, 'Could not open the link: $e', tone: AppMessageTone.error);
    }
  }

  void _showPluginDetails(ExtensionPlugin plugin) {
    final installed = _manager.installed.firstWhere(
      (e) => e.internalName == plugin.internalName,
      orElse: () => InstalledExtension(internalName: '', name: '', version: 0, path: ''),
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        final note = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant, height: 1.4);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(plugin.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(
                '${plugin.repoName.isEmpty ? 'CloudStream' : plugin.repoName} · v${plugin.version}'
                '${plugin.language.isNotEmpty ? ' · ${plugin.language}' : ''}',
                style: note,
              ),
              if (plugin.authors.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('By ${plugin.authors.join(', ')}', style: note),
              ],
              if (plugin.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(plugin.description, style: const TextStyle(fontSize: 13, height: 1.45)),
              ],
              if (plugin.tvTypes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final type in plugin.tvTypes)
                    Chip(
                      label: Text(type, style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                ]),
              ],
              const SizedBox(height: 12),
              Row(children: [
                if (plugin.repositoryUrl.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _openUrl(plugin.repositoryUrl),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Source'),
                  ),
                if (plugin.status != 1 || plugin.apiVersion > 1) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      [
                        if (plugin.status == 0) 'Marked down',
                        if (plugin.status == 2) 'Marked slow',
                        if (plugin.status == 3) 'Beta',
                        if (plugin.apiVersion > 1) 'API v${plugin.apiVersion}',
                      ].join(' · '),
                      style: note.copyWith(color: scheme.error),
                    ),
                  ),
                ],
                const Spacer(),
                if (installed.internalName.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _confirmUninstall(context, _manager, plugin.internalName, plugin.name);
                    },
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text('Uninstall'),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _install(plugin);
                    },
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: const Text('Install'),
                  ),
              ]),
            ]),
          ),
        );
      },
    );
  }

  String? _filterRepo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    final spec = ProfileScope.of(context);
    final showNsfw = spec.contentSource == ContentSource.adult;
    final indexed = _index.where((r) => !r.nsfw || showNsfw).toList();
    final filter = _filterRepo;
    final available = filter == null ? _manager.available : _manager.available.where((p) => p.repoUrl == filter).toList();
    final updates = _manager.available.where(_manager.hasUpdate).length;
    var filterLabel = filter ?? '';
    for (final repo in _manager.repos) {
      if (repo.url == filter) {
        filterLabel = repo.name.isEmpty ? repo.url : repo.name;
        break;
      }
    }
    return AnimatedBuilder(
      animation: Listenable.merge([_manager, ProviderRegistry.instance]),
      builder: (context, _) => Column(children: [
        _SectionCard(
          title: 'Community repositories',
          child: Column(children: [
            Row(children: [
              Expanded(
                child: Text(
                  'From the CloudStream wiki · new extensions appear here automatically',
                  style: note,
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _indexLoading ? null : _loadIndex,
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ]),
            if (_indexLoading) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
            if (!_indexLoading && indexed.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _index.isEmpty ? 'Could not read the CloudStream wiki right now.' : 'No repositories listed for this profile.',
                  style: note,
                ),
              ),
            if (indexed.isNotEmpty) ...[
              Row(children: [
                Text('${indexed.length} repositories', style: note),
                const Spacer(),
                TextButton(
                  onPressed: _busy ? null : () => _addAll(indexed),
                  child: const Text('Add all'),
                ),
              ]),
              SizedBox(
                height: 300,
                child: ListView.builder(
                  itemCount: indexed.length,
                  itemBuilder: (context, i) {
                    final repo = indexed[i];
                    final added = _manager.repos.any((r) => r.url == repo.url);
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(repo.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
                      subtitle: Text(
                        [if (repo.nsfw) '18+', if (repo.shortcode.isNotEmpty) repo.shortcode, repo.host].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: note,
                      ),
                      trailing: added
                          ? const Icon(Icons.check_circle_outline)
                          : TextButton(
                              onPressed: _busy ? null : () => _addOne(repo),
                              child: const Text('Add'),
                            ),
                    );
                  },
                ),
              ),
            ],
          ]),
        ),
        _SectionCard(
          title: 'Repositories',
          child: Column(children: [
            for (final repo in _manager.repos)
              ListTile(
                selected: _filterRepo == repo.url,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_filterRepo == repo.url ? Icons.filter_alt_rounded : Icons.link_rounded),
                title: Text(repo.name.isEmpty ? repo.url : repo.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                subtitle: Text(repo.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: note),
                onTap: () => setState(() => _filterRepo = _filterRepo == repo.url ? null : repo.url),
                trailing: IconButton(
                  tooltip: 'Remove repository and its extensions',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _removeRepo(repo),
                ),
              ),
            if (_manager.repos.isEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('No repository yet. Add one below.', style: note)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _repoField,
                  onSubmitted: (_) => _addRepo(),
                  decoration: const InputDecoration(isDense: true, hintText: 'Repository URL or shortcode', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _busy ? null : _addRepo, child: const Text('Add')),
            ]),
          ]),
        ),
        _SectionCard(
          title: 'Available extensions',
          child: Column(children: [
            Row(children: [
              Expanded(
                child: Text(
                  filter == null ? '${available.length} extensions' : '${available.length} in $filterLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: note,
                ),
              ),
              if (filter != null)
                TextButton(onPressed: () => setState(() => _filterRepo = null), child: const Text('Clear')),
              if (updates > 0)
                TextButton.icon(
                  onPressed: _busy ? null : _updateAll,
                  icon: const Icon(Icons.system_update_alt_rounded, size: 16),
                  label: Text('Update all ($updates)'),
                ),
            ]),
            if (_manager.loading) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
            if (!_manager.loading && available.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _manager.repos.isEmpty
                      ? 'Add a CloudStream repository to list its extensions.'
                      : filter != null
                          ? 'No extensions in this repository.'
                          : 'No extensions found in the added repositories.',
                  style: note,
                ),
              ),
            if (available.isNotEmpty)
              SizedBox(
                height: 420,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: available.length,
                  itemBuilder: (context, index) {
                    final plugin = available[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.extension_outlined),
                      onTap: () => _showPluginDetails(plugin),
                      title: Text(plugin.name, style: const TextStyle(fontSize: 14)),
                      subtitle: Text(
                        [
                          if (plugin.authors.isNotEmpty) plugin.authors.join(', '),
                          'v${plugin.version}',
                          if (plugin.tvTypes.isNotEmpty) plugin.tvTypes.take(3).join(' / '),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: note,
                      ),
                      trailing: _pending == 'install:${plugin.internalName}'
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : !plugin.working
                              ? Tooltip(
                                  message: 'This repository marks the extension as unavailable',
                                  child: FilledButton.tonal(
                                    onPressed: _busy ? null : () => _install(plugin),
                                    child: const Text('Install anyway'),
                                  ),
                                )
                              : _manager.hasUpdate(plugin)
                                  ? FilledButton.tonal(onPressed: _busy ? null : () => _install(plugin), child: const Text('Update'))
                                  : _manager.isInstalled(plugin)
                                      ? const Icon(Icons.check_circle_outline)
                                      : FilledButton.tonal(onPressed: _busy ? null : () => _install(plugin), child: const Text('Install')),
                    );
                  },
                ),
              ),
          ]),
        ),
        _SectionCard(
          title: 'Installed extensions',
          child: Column(children: [
            if (_manager.installed.isEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Nothing installed yet.', style: note)),
            for (final ext in _manager.installed)
              Builder(builder: (context) {
                final registry = ProviderRegistry.instance;
                final supportedRuntime = registry.extensionsSupported;
                final loaded = registry.isPathLoaded(ext.path);
                final loading = registry.isPathLoading(ext.path) || (ext.enabled && registry.isLoading && !loaded);
                final error = registry.errorForPath(ext.path);
                final status = !ext.enabled
                    ? 'Disabled'
                    : !supportedRuntime
                        ? 'Not runnable on this platform'
                        : loaded
                            ? 'Loaded'
                            : error != null
                                ? 'Error: $error'
                                : loading
                                    ? 'Loading…'
                                    : 'Not loaded';
                final color = error != null && ext.enabled ? scheme.error : null;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: loading
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(error != null && ext.enabled ? Icons.error_outline_rounded : Icons.extension_rounded, color: color),
                  title: Text(ext.name, style: const TextStyle(fontSize: 14)),
                  subtitle: Text(
                    'v${ext.version}${ext.authors.isNotEmpty ? ' · ${ext.authors.join(', ')}' : ''} · $status',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: note.copyWith(color: color),
                  ),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Switch(value: ext.enabled, onChanged: _pending != null ? null : (v) => _toggleEnabled(ext, v)),
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: _busy ? null : () => _confirmUninstall(context, _manager, ext.internalName, ext.name),
                    ),
                  ]),
                );
              }),
          ]),
        ),
        _SectionCard(
          title: 'Runtime providers',
          child: AnimatedBuilder(
            animation: ProviderRegistry.instance,
            builder: (context, _) {
              final registry = ProviderRegistry.instance;
              if (!registry.extensionsSupported) {
                return Text('CloudStream extensions are not supported on this platform.', style: note);
              }
              final errors = [
                if (registry.runtimeError != null) registry.runtimeError!,
                ...registry.pluginErrors.values,
              ];
              final options = registry.optionsFor(spec.id);
              final activeId = registry.activeProvider(spec.id)?.apiName ?? '';
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (registry.isLoading)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
                if (options.length > 1) ...[
                  Text('Active provider for ${spec.displayName}', style: note.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  DropdownButton<String>(
                    key: const ValueKey('settings-active-provider'),
                    isExpanded: true,
                    value: activeId,
                    items: [
                      for (final option in options)
                        DropdownMenuItem(
                          value: option.id,
                          child: Text(
                            option.isExtension ? option.name : '${option.name} (built-in)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13.5),
                          ),
                        ),
                    ],
                    onChanged: (value) => registry.setActive(spec.id, value == null || value.isEmpty ? null : value),
                  ),
                  const SizedBox(height: 4),
                ],
                if (registry.extensions.isEmpty && !registry.isLoading)
                  Text(
                    'No provider loaded. Install an extension above and keep it enabled; it loads automatically.',
                    style: note,
                  ),
                for (final provider in registry.extensions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.play_circle_outline_rounded),
                    title: Text(provider.apiName, style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      [
                        if (provider.supportedTypes.isNotEmpty) provider.supportedTypes.join(' / '),
                        provider.mainUrl,
                        provider.lang,
                      ].where((e) => e.isNotEmpty).join(' · '),
                      style: note,
                    ),
                  ),
                // Runtime errors stay visible even when nothing loaded: a missing
                // runtime, a broken .cs3 or an unsupported plugin must not look
                // like "no extensions installed".
                for (final error in errors)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(error, style: note.copyWith(color: scheme.error)),
                  ),
                const SizedBox(height: 4),
                TextButton.icon(
                  key: const ValueKey('settings-reload-providers'),
                  onPressed: registry.isLoading
                      ? null
                      : () async {
                          try {
                            await registry.reload();
                          } catch (e) {
                            if (context.mounted) {
                              showAppMessage(context, 'Reload failed: $e', tone: AppMessageTone.error);
                            }
                          }
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Reload providers'),
                ),
              ]);
            },
          ),
        ),
        _SectionCard(
          title: 'Runtime cache',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              _cacheBytes == null
                  ? 'Measuring the temporary extension cache…'
                  : 'Temporary unpacked extension files: ${_formatBytes(_cacheBytes!)}. '
                      'Clearing this keeps your installed extensions; they are unpacked again next time they load.',
              style: note.copyWith(height: 1.4),
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              key: const ValueKey('settings-clear-runtime-cache'),
              onPressed: _clearingCache || _cacheBytes == null ? null : _clearCache,
              icon: _clearingCache
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.cleaning_services_outlined, size: 16),
              label: Text(_clearingCache ? 'Clearing…' : 'Clear extension runtime cache'),
            ),
          ]),
        ),
        _SectionCard(
          title: 'How this works',
          child: Text(
            'Repositories and downloaded extensions are stored on this device. On Android and Windows, enabled extensions are loaded by the Streamix runtime and their providers can be selected from the button on the Home screen.',
            style: note.copyWith(height: 1.45),
          ),
        ),
      ]),
    );
  }
}

class _AboutSection extends StatefulWidget {
  const _AboutSection();

  @override
  State<_AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends State<_AboutSection> {
  bool _checkingUpdate = false;
  bool _exportingDiagnostics = false;

  Future<void> _exportDiagnostics() async {
    if (_exportingDiagnostics) return;
    setState(() => _exportingDiagnostics = true);
    try {
      final file = await Diagnostics.instance.exportReport();
      await Clipboard.setData(ClipboardData(text: await Diagnostics.instance.buildReport()));
      if (!mounted) return;
      showAppMessage(
        context,
        'Diagnostics copied to the clipboard and saved to ${file.path}',
        tone: AppMessageTone.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppMessage(context, 'Could not export diagnostics: $e', tone: AppMessageTone.error);
    } finally {
      if (mounted) setState(() => _exportingDiagnostics = false);
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      await UpdateService.checkManually(context);
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SectionCard(
      title: 'Streamix',
      child: Column(children: [
        _KeyValue('Version', kAppVersionLabel),
        _KeyValue('Design', 'Material 3 Expressive'),
        const Divider(height: Space.xl),
        ListTile(
          key: const ValueKey('settings-check-updates'),
          contentPadding: EdgeInsets.zero,
          leading: _checkingUpdate
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.system_update_rounded),
          title: const Text('Check for updates', style: TextStyle(fontSize: 14)),
          subtitle: Text('Current version $kAppVersion', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
          onTap: _checkingUpdate ? null : _checkForUpdates,
        ),
        ListTile(
          key: const ValueKey('settings-export-diagnostics'),
          contentPadding: EdgeInsets.zero,
          leading: _exportingDiagnostics
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.bug_report_outlined),
          title: const Text('Export diagnostics', style: TextStyle(fontSize: 14)),
          subtitle: Text('Saves a log report to Documents/Streamix and copies it to the clipboard', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
          onTap: _exportingDiagnostics ? null : _exportDiagnostics,
        ),
        const Divider(height: Space.xl),
        _KeyValue('Movies & Series', 'Castle / Plavio'),
        _KeyValue('YouTube', 'InnerTube + youtube_explode'),
        _KeyValue('Adult videos', 'PornHat'),
        _KeyValue('Adult shorts', 'FikFap / RedGifs'),
        const SizedBox(height: Space.m),
        Text(
          'Everything is streamed; nothing is stored on device except your watch history and preferences.',
          style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant, height: 1.4),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- small rows

class _SwitchRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({required this.title, required this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontSize: 14)),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _KeyValue extends StatelessWidget {
  final String label;
  final String value;

  const _KeyValue(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(children: [
        Expanded(child: Text(label, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5))),
        Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
