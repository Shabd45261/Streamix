import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../design/color.dart';
import '../design/tokens.dart';
import 'primitives/app_message.dart';
import 'primitives/app_sheet.dart';

/// Opens the "Add to collection" checklist: existing collections with a tick
/// box each, plus a "New collection…" row that creates one and adds [entry].
Future<void> showAddToCollectionSheet(
  BuildContext context,
  SavedEntry entry, {
  String title = 'Add to collection',
  String newLabel = 'New collection…',
  String defaultName = 'My collection',
}) {
  return showAppSheet<void>(
    context,
    builder: (_) => _AddToCollectionSheet(
      entry: entry,
      title: title,
      newLabel: newLabel,
      defaultName: defaultName,
    ),
  );
}

class _AddToCollectionSheet extends StatelessWidget {
  final SavedEntry entry;
  final String title;
  final String newLabel;
  final String defaultName;

  const _AddToCollectionSheet({
    required this.entry,
    required this.title,
    required this.newLabel,
    required this.defaultName,
  });

  Future<void> _createCollection(BuildContext context, AppState app) async {
    final controller = TextEditingController(text: defaultName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(newLabel.replaceAll('…', '').replaceAll('...', '')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
          onSubmitted: (v) => Navigator.pop(dialogCtx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogCtx, controller.text), child: const Text('Create')),
        ],
      ),
    );
    controller.dispose();
    final clean = (name ?? '').trim();
    if (clean.isEmpty || !context.mounted) return;
    await app.createCollection(clean);
    await app.addToCollection(clean, entry);
    if (context.mounted) showAppMessage(context, 'Added to "$clean".', tone: AppMessageTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final names = app.collectionNames;
    final scheme = Theme.of(context).colorScheme;
    return AppSheet(
      padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.l),
      children: [
        Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          IconButton(
            tooltip: 'Done',
            icon: const Icon(Icons.check_rounded),
            onPressed: () => Navigator.pop(context),
          ),
        ]),
        if (names.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s),
            child: Text('No collections yet. Create one below.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
          ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final name in names)
                CheckboxListTile(
                  key: ValueKey('collection-check-$name'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  value: app.isInCollection(name, entry.id),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${app.collectionEntries(name).length} items', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                  onChanged: (checked) async {
                    if (checked == true) {
                      await app.addToCollection(name, entry);
                    } else {
                      await app.removeFromCollection(name, entry.id);
                    }
                    if (context.mounted) {
                      showAppMessage(context, checked == true ? 'Added to "$name".' : 'Removed from "$name".');
                    }
                  },
                ),
              ListTile(
                key: const ValueKey('collection-new'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add_rounded),
                title: Text(newLabel),
                onTap: () => _createCollection(context, app),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
