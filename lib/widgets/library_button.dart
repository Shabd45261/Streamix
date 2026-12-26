import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import 'primitives/app_message.dart';

/// Shows a toast that offers to undo [onUndo].
void showUndoMessage(BuildContext context, String message, VoidCallback onUndo, {AppMessageTone tone = AppMessageTone.neutral}) {
  showAppMessage(
    context,
    message,
    tone: tone,
    action: SnackBarAction(label: 'Undo', onPressed: onUndo),
  );
}

/// Adds or removes [entry] from the Library of the profile that owns its
/// content type (not whichever profile happens to be active). Shows a toast
/// with Undo and returns the new saved state.
Future<bool> toggleLibraryEntry(BuildContext context, SavedEntry entry, {bool undo = true}) async {
  final app = context.read<AppState>();
  final wasSaved = app.inWatchlist(entry.id, type: entry.type);
  final nowSaved = await app.setWatchlisted(entry, !wasSaved);
  if (context.mounted) {
    showAppMessage(
      context,
      nowSaved ? 'Added to Library.' : 'Removed from Library.',
      tone: nowSaved ? AppMessageTone.success : AppMessageTone.neutral,
      action: undo ? SnackBarAction(label: 'Undo', onPressed: () => app.setWatchlisted(entry, wasSaved)) : null,
    );
  }
  return nowSaved;
}

/// Adds or removes [entry] from Liked for the profile that owns its content
/// type, with a toast and Undo. Returns the new liked state.
Future<bool> toggleLikedEntry(BuildContext context, SavedEntry entry, {bool undo = true, String addedText = 'Added to Liked.', String removedText = 'Removed from Liked.'}) async {
  final app = context.read<AppState>();
  final wasLiked = app.isLiked(entry.id, type: entry.type);
  await app.setLiked(entry.id, !wasLiked, entry: entry);
  if (context.mounted) {
    showAppMessage(
      context,
      wasLiked ? removedText : addedText,
      tone: wasLiked ? AppMessageTone.neutral : AppMessageTone.success,
      action: undo ? SnackBarAction(label: 'Undo', onPressed: () => app.setLiked(entry.id, wasLiked, entry: entry)) : null,
    );
  }
  return !wasLiked;
}

/// The one reusable "Add to Library" / "In Library" button. It reflects the
/// saved state for the entry's own profile and shows a spinner while saving.
class LibraryToggleButton extends StatefulWidget {
  final SavedEntry entry;
  final bool glass;
  final bool expanded;

  const LibraryToggleButton({super.key, required this.entry, this.glass = false, this.expanded = false});

  @override
  State<LibraryToggleButton> createState() => _LibraryToggleButtonState();
}

class _LibraryToggleButtonState extends State<LibraryToggleButton> {
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await toggleLibraryEntry(context, widget.entry);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = context.watch<AppState>().inWatchlist(widget.entry.id, type: widget.entry.type);
    final icon = _busy
        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(saved ? Icons.check_rounded : Icons.bookmark_add_outlined, size: 18);
    final label = Text(saved ? 'In Library' : 'Add to Library');
    if (widget.glass) {
      final style = OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: BorderSide(color: Colors.white.withValues(alpha: .45)),
        backgroundColor: Colors.black.withValues(alpha: .25),
      );
      return widget.expanded
          ? Expanded(child: OutlinedButton.icon(style: style, onPressed: _busy ? null : _toggle, icon: icon, label: label))
          : OutlinedButton.icon(style: style, onPressed: _busy ? null : _toggle, icon: icon, label: label);
    }
    return FilledButton.tonalIcon(onPressed: _busy ? null : _toggle, icon: icon, label: label);
  }
}
