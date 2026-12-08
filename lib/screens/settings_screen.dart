import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets/profile_switcher.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
      children: [
        Row(children: [
          const ProfileSwitcher(),
          const SizedBox(width: 12),
          const Text('Settings', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 16),
        _card(
          title: 'Profile visibility',
          icon: Icons.visibility_outlined,
          child: Column(children: [
            for (final p in ProfileType.values)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: CircleAvatar(
                  radius: 14,
                  backgroundColor: AppColors.surface2,
                  child: Text(p.letter, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
                title: Text(p.label, style: const TextStyle(fontSize: 14)),
                subtitle: Text(app.hidden[p] == true ? 'Hidden from switcher' : 'Visible', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                value: app.hidden[p] != true,
                onChanged: (v) => app.setHidden(p, !v),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        _card(
          title: 'Playback',
          icon: Icons.play_circle_outline,
          child: Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Autoplay next short', style: TextStyle(fontSize: 14)),
              subtitle: const Text('Continue automatically in the shorts feed', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              value: true,
              onChanged: (_) {},
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Data saver', style: TextStyle(fontSize: 14)),
              subtitle: const Text('Prefer lower quality streams', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              value: false,
              onChanged: (_) {},
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _card(
          title: 'Ads',
          icon: Icons.campaign_outlined,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('A short sponsored ad may play once per day on launch and before normal video playback. Shorts do not show pre-roll ads.', style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.4)),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => app.triggerAd('manual'),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Preview ad'),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _card(
          title: 'Data',
          icon: Icons.storage_outlined,
          child: Column(children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history),
              title: const Text('Clear watch history', style: TextStyle(fontSize: 14)),
              subtitle: Text('${app.history.length} entries', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => app.clearHistory(),
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cleaning_services_outlined),
              title: const Text('Clear cache', style: TextStyle(fontSize: 14)),
              subtitle: const Text('Image and video cache', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cache clear is not available in this build.')));
              },
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _card(
          title: 'About',
          icon: Icons.info_outline,
          child: Column(children: const [
            _kv('App', 'Streamix'),
            _kv('Version', '1.0.4+282 (Flutter)'),
            _kv('Movies & Series', 'Castle / Plavio sources'),
            _kv('YouTube', 'Direct extraction (youtube_explode_dart)'),
            _kv('Adult videos', 'PornHat'),
            _kv('Adult shorts', 'FikFap / RedGifs'),
            _kv('Design', 'Material 3'),
          ]),
        ),
        const SizedBox(height: 18),
        Center(child: Text('Made with ♥ for Streamix', style: TextStyle(color: AppColors.muted.withValues(alpha: .7), fontSize: 11))),
      ],
    );
  }

  Widget _card({required String title, required IconData icon, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .04))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 17, color: AppColors.accent),
          ),
          const SizedBox(width: 10),
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 10),
        child,
      ]),
    );
  }
}

class _kv extends StatelessWidget {
  final String k;
  final String v;
  const _kv(this.k, this.v);
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(child: Text(k, style: const TextStyle(color: AppColors.muted, fontSize: 12.5))),
        Text(v, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
