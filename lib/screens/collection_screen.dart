import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../design/color.dart';
import '../player_session.dart';
import '../services/playback_resolver.dart';
import '../watch/watch_page.dart';
import '../widgets/common.dart';
import '../widgets/library_button.dart';
import '../widgets/primitives/app_message.dart';
import 'detail_screen.dart';
import 'player_screen.dart';

/// One user-made collection (playlist): entries open their media, can be
/// reordered by moving them to the top, removed with Undo, and the collection
/// itself can be renamed or deleted.
class CollectionScreen extends StatelessWidget {
  final String name;
  final String itemLabel;
  const CollectionScreen({super.key, required this.name, this.itemLabel = 'items'});

  Future<void> _rename(BuildContext context, AppState app) async {
    final controller = TextEditingController(text: name);
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename collection'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    final clean = (next ?? '').trim();
    if (clean.isEmpty || clean == name || !context.mounted) return;
    final ok = await app.renameCollection(name, clean);
    if (!context.mounted) return;
    if (ok) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => CollectionScreen(name: clean, itemLabel: itemLabel)));
    } else {
      showAppMessage(context, 'A collection named "$clean" already exists.', tone: AppMessageTone.error);
    }
  }

  Future<void> _delete(BuildContext context, AppState app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "$name"?'),
        content: Text('The collection and its ${app.collectionEntries(name).length} $itemLabel will be removed. The media itself stays in your Library.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await app.deleteCollection(name);
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final list = app.collectionEntries(name);
    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Rename',
            icon: const Icon(Icons.drive_file_rename_outline),
            onPressed: () => _rename(context, app),
          ),
          IconButton(
            tooltip: 'Delete collection',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context, app),
          ),
        ],
      ),
      body: list.isEmpty
          ? EmptyState(
              message: 'Nothing in "$name" yet.\nUse Add to collection on any title to add it here.',
              icon: Icons.playlist_play,
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 40),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final e = list[i];
                return ListTile(
                  key: ValueKey('collection-$name-${e.id}'),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(width: 86, height: 48, child: NetImage(e.poster, fallback: Icons.play_circle_outline)),
                  ),
                  title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(e.type.isEmpty ? itemLabel : e.type, style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (i > 0)
                      IconButton(
                        tooltip: 'Move to top',
                        icon: const Icon(Icons.vertical_align_top_rounded, size: 19),
                        onPressed: () => app.reorderCollectionEntry(name, i, 0),
                      ),
                    IconButton(
                      tooltip: 'Remove from collection',
                      icon: const Icon(Icons.delete_outline, size: 19),
                      onPressed: () async {
                        await app.removeFromCollection(name, e.id);
                        if (!context.mounted) return;
                        showUndoMessage(context, 'Removed "${e.title}".', () => app.addToCollectionAt(name, e, i));
                      },
                    ),
                  ]),
                  onTap: () => _openSavedEntry(context, e),
                );
              },
            ),
    );
  }
}

void _openSavedEntry(BuildContext context, SavedEntry e) {
  final m = e.toMedia();
  if (m.isMovieLike || m.source.startsWith('ext:')) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: m)));
    return;
  }
  if (m.type == 'youtube') {
    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(item: m)));
    return;
  }
  final session = context.read<PlayerSession>();
  unawaited(session.start(m, loader: () => resolveStreams(m)));
  Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
}
