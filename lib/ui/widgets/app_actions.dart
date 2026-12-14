import 'package:flutter/material.dart';

import '../../core/app_entry.dart';
import '../../core/categories.dart';
import '../../data/settings.dart';
import '../labels.dart';
import '../scope.dart';
import 'app_icon.dart';

/// Actions on an app (spec-viste-app §5): the app's own shortcuts first,
/// then libreGLIDE's actions.
Future<void> showAppActions(BuildContext context, AppEntry app) {
  final scope = AppScope.of(context);
  final controller = scope.controller;
  final settings = scope.settings;
  final l = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);

  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    // With many shortcuts the sheet grows: it scrolls instead of overflowing.
    isScrollControlled: true,
    builder: (sheetContext) {
      final isFavorite = settings.isFavorite(app.id);
      final category = controller.categoryOf(app);
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: AppIconView(app: app, size: 44),
                  title: Text(
                    app.label,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  subtitle: Text(categoryLabel(l, category)),
                ),
                const Divider(indent: 24, endIndent: 24),
                _Shortcuts(app: app),
                ListTile(
                  leading: Icon(
                    isFavorite
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                  ),
                  title: Text(isFavorite ? l.removeFavorite : l.addToDock),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    if (isFavorite) {
                      // Frees only this app's slot: the others stay put.
                      settings.removeFavorite(app.id);
                    } else if (!controller.addToDock(app)) {
                      messenger?.showSnackBar(
                        SnackBar(
                          content: Text(
                            l.favoritesFull(SettingsController.maxFavorites),
                          ),
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.category_rounded),
                  title: Text(l.changeCategory),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _pickCategory(context, app);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.visibility_off_rounded),
                  title: Text(l.hideApp),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    settings.setHidden(app.id, true);
                    messenger?.showSnackBar(
                      SnackBar(
                        content: Text(l.appHidden(app.label)),
                        action: SnackBarAction(
                          label: l.undo,
                          onPressed: () => settings.setHidden(app.id, false),
                        ),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: Text(l.appInfo),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    controller.openAppInfo(app);
                  },
                ),
                if (!app.isSystem)
                  ListTile(
                    leading: const Icon(Icons.delete_outline_rounded),
                    title: Text(l.uninstall),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      controller.uninstall(app);
                    },
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The app's shortcuts ("New chat", a recent conversation): the first
/// [_shown], then the others on request. Android gives them in a few
/// milliseconds: they slide in while the sheet comes up. During detox a
/// blocked app's shortcut asks for the PIN, like the app.
class _Shortcuts extends StatefulWidget {
  const _Shortcuts({required this.app});

  final AppEntry app;

  @override
  State<_Shortcuts> createState() => _ShortcutsState();
}

class _ShortcutsState extends State<_Shortcuts> {
  static const _shown = 4;
  static const _iconSize = 32.0;

  List<AppShortcut> _list = const [];
  bool _all = false;
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    final px = (_iconSize * MediaQuery.devicePixelRatioOf(context)).round();
    AppScope.of(context).controller
        .shortcuts(widget.app, size: px)
        .then((list) {
          if (mounted) setState(() => _list = list);
        });
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).controller;
    final l = context.l10n;
    // One more than [_shown]: show it rather than "1 more".
    final visible = _all || _list.length <= _shown + 1
        ? _list
        : _list.take(_shown).toList();
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: _list.isEmpty
          ? const SizedBox(width: double.infinity)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final s in visible)
                  ListTile(
                    leading: SizedBox.square(
                      dimension: _iconSize,
                      child: s.icon == null
                          ? const Icon(Icons.shortcut_rounded)
                          : Image.memory(s.icon!, gaplessPlayback: true),
                    ),
                    title: Text(
                      s.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      controller.launchShortcut(widget.app, s);
                    },
                  ),
                if (visible.length < _list.length)
                  ListTile(
                    leading: const Icon(Icons.expand_more_rounded),
                    title: Text(l.moreShortcuts(_list.length - visible.length)),
                    onTap: () => setState(() => _all = true),
                  ),
                const Divider(indent: 24, endIndent: 24),
              ],
            ),
    );
  }
}

Future<void> _pickCategory(BuildContext context, AppEntry app) {
  final scope = AppScope.of(context);
  final settings = scope.settings;
  final l = context.l10n;
  final override = settings.categoryOverrides[app.packageName];

  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (context, scrollController) => RadioGroup<AppCategory?>(
        groupValue: override,
        onChanged: (value) {
          Navigator.pop(sheetContext);
          settings.setCategoryOverride(app.packageName, value);
        },
        child: ListView(
          controller: scrollController,
          children: [
            RadioListTile<AppCategory?>(
              value: null,
              title: Text(l.automaticCategory),
              secondary: const Icon(Icons.auto_awesome_rounded),
            ),
            const Divider(indent: 24, endIndent: 24),
            for (final c in defaultCategoryOrder)
              RadioListTile<AppCategory?>(
                value: c,
                title: Text(categoryLabel(l, c)),
                secondary: Icon(categoryIcon(c)),
              ),
          ],
        ),
      ),
    ),
  );
}
