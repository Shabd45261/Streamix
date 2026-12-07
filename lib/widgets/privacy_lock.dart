import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../theme.dart';

/// Full-screen PIN gate for the private Adult profile.
class PrivacyLock extends StatefulWidget {
  const PrivacyLock({super.key});

  @override
  State<PrivacyLock> createState() => _PrivacyLockState();
}

class _PrivacyLockState extends State<PrivacyLock> {
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final app = context.read<AppState>();
    final pin = _pin.text.trim();
    if (!app.hasPin) {
      if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
        setState(() => _error = 'Choose a 4-digit PIN.');
        return;
      }
      if (pin != _confirm.text.trim()) {
        setState(() => _error = 'The PINs do not match.');
        return;
      }
      await app.setPin(pin);
      app.unlockAdult();
    } else {
      if (app.verifyPin(pin)) {
        app.unlockAdult();
      } else {
        HapticFeedback.vibrate();
        setState(() => _error = 'Wrong PIN. Try again.');
        _pin.clear();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final creating = !app.hasPin;
    return Material(
      color: AppColors.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [AppColors.adult.withValues(alpha: .85), AppColors.adult.withValues(alpha: .3)]),
                ),
                child: const Icon(Icons.lock_rounded, size: 38, color: Colors.white),
              ),
              const SizedBox(height: 18),
              const Text('Adult profile is private', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900), textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text(
                creating ? 'Create a PIN to keep this profile on this device.' : 'Enter your PIN to unlock.',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              TextField(
                controller: _pin,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, letterSpacing: 10, fontWeight: FontWeight.w800),
                decoration: InputDecoration(hintText: creating ? 'New PIN' : 'PIN', counterText: ''),
                onSubmitted: (_) => _submit(),
              ),
              if (creating) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _confirm,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, letterSpacing: 10, fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(hintText: 'Confirm PIN', counterText: ''),
                  onSubmitted: (_) => _submit(),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: AppColors.accent, fontSize: 12.5)),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.adult, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _submit,
                  child: Text(creating ? 'Create PIN & unlock' : 'Unlock', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  final next = app.visibleProfiles.firstWhere((p) => p != ProfileType.adult, orElse: () => ProfileType.movies);
                  app.setProfile(next);
                },
                child: Text('Switch to ${app.visibleProfiles.firstWhere((p) => p != ProfileType.adult, orElse: () => ProfileType.movies).label} profile'),
              ),
              const Text('Your PIN stays on this device. Video history for this profile is kept separate.', style: TextStyle(color: AppColors.muted, fontSize: 10.5), textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
    );
  }
}
