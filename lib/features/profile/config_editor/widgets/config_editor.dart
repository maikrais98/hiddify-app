import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/router/go_router/helper/active_breakpoint_notifier.dart';
import 'package:hiddify/core/theme/blizzard_tokens.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_page.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_sheet.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_surface.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_toolbar.dart';
import 'package:hiddify/features/profile/add/phone_import/phone_import_notifier.dart';
import 'package:hiddify/features/profile/config_editor/config_editor_data.dart';
import 'package:hiddify/features/profile/config_editor/model/config_document.dart';
import 'package:hiddify/features/profile/config_editor/model/config_schema.dart';
import 'package:hiddify/features/profile/config_editor/model/field_docs.dart';
import 'package:hiddify/features/profile/config_editor/pages/protocol_picker_page.dart';
import 'package:hiddify/features/profile/config_editor/pages/proxy_editor_page.dart';
import 'package:hiddify/features/profile/config_editor/pages/proxy_wizard_page.dart';
import 'package:hiddify/features/profile/config_editor/widgets/editor_heading.dart';
import 'package:hiddify/features/profile/config_editor/widgets/protocol_avatar.dart';
import 'package:hiddify/features/profile/details/json_editor.dart';
import 'package:hiddify/features/proxy/widget/insecure_proxy.dart';
import 'package:hiddify/features/settings/widget/blizzard_settings_group.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service_provider.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The proxies and endpoints of a config as a list: a tap edits one in a form built from the core's schema, and
/// "Add proxy" takes proxy links from a QR code or the clipboard, or picks a protocol and walks through a short
/// wizard. [onChanged] gets the whole config as JSON after every change.
class ConfigEditor extends HookConsumerWidget {
  const ConfigEditor({super.key, required this.json, required this.onChanged, this.padding = EdgeInsets.zero});

  /// The config as it was when the editor opened; later changes come from the editor itself.
  final String json;
  final ValueChanged<String> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final s = t.pages.configEditor;
    final data = ref.watch(configEditorDataProvider);
    final document = useState(useMemoized(() => ConfigDocument.tryParse(json) ?? ConfigDocument.empty()));
    final query = useState('');
    final searching = useState(false);
    final edits = useState(0);
    final doc = document.value;
    final docs = data.value?.docs ?? FieldDocs.empty;

    void commit() {
      edits.value++;
      onChanged(doc.encode());
    }

    List<String> tagsExcept(String? tag) => doc.tags.where((t) => t != tag).toList();

    Future<void> edit(ConfigItemKind kind, int index) async {
      final item = doc.items(kind)[index];
      final edited = await ProxyEditorPage.open(
        context,
        kind: kind,
        item: item,
        otherTags: tagsExcept(item['tag'] as String?),
      );
      if (edited == null) return;
      doc.replace(kind, index, edited);
      commit();
    }

    void duplicate(ConfigItemKind kind, int index) {
      final copy = deepCopy(doc.items(kind)[index])! as Map<String, dynamic>;
      copy['tag'] = doc.uniqueTag(copy['tag'] as String? ?? copy['type'] as String? ?? 'proxy');
      doc.insert(kind, index + 1, copy);
      commit();
    }

    void remove(ConfigItemKind kind, int index) {
      final removed = doc.removeAt(kind, index);
      commit();
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(s.removed(name: removed['tag'] as String? ?? removed['type'] as String? ?? '')),
            action: SnackBarAction(
              label: t.common.undo,
              onPressed: () {
                doc.insert(kind, index, removed);
                commit();
              },
            ),
          ),
        );
    }

    /// Adds the proxies of [text], links from a QR code or the clipboard, as the core reads them.
    Future<void> importLinks(String? text) async {
      final toast = ref.read(inAppNotificationControllerProvider);
      if (text == null || text.trim().isEmpty) {
        toast.showErrorToast(s.importEmpty);
        return;
      }
      final result = await ref.read(hiddifyCoreServiceProvider).parseContent(text.trim()).run();
      if (!context.mounted) return;
      result.match((error) => toast.showErrorToast(s.importFailed(error: error)), (json) {
        if (json == null) {
          toast.showErrorToast(s.importProtected);
          return;
        }
        final added = doc.importFrom(json);
        if (added == 0) {
          toast.showErrorToast(s.importEmpty);
          return;
        }
        commit();
        toast.showSuccessToast(s.imported(count: added));
      });
    }

    Future<void> addManually() async {
      final editorData = await ref.read(configEditorDataProvider.future);
      if (!context.mounted) return;
      final picked = await ProtocolPickerPage.open(context, editorData);
      if (picked == null || !context.mounted) return;
      final draft = await ProxyWizardPage.open(
        context,
        kind: picked.kind,
        type: picked.type,
        tags: doc.tags,
        data: editorData,
      );
      if (draft == null || !context.mounted) return;
      final added = await ProxyEditorPage.open(
        context,
        kind: picked.kind,
        item: draft,
        otherTags: doc.tags,
        isNew: true,
      );
      if (added == null) return;
      doc.add(picked.kind, added);
      commit();
    }

    Future<void> add() async {
      // isAndroidTelevision asks dart:io's Platform, which a web build does not have
      final canScan =
          PlatformUtils.usesIOSLayout ||
          (!PlatformUtils.isDesktop && !(PlatformUtils.isMobile && await isAndroidTelevision()));
      if (!context.mounted) return;
      final source = await showBlizzardSheet<_AddSource>(
        context: context,
        showDragHandle: true,
        builder: (_) => _AddSourceSheet(canScan: canScan, t: t),
      );
      if (!context.mounted) return;
      switch (source) {
        case null:
          return;
        case _AddSource.qrCode:
          final scanned = await ref.read(dialogNotifierProvider.notifier).showQrScanner();
          // a closed scanner is no choice, not an empty code
          if (scanned == null || !context.mounted) return;
          await importLinks(scanned);
        case _AddSource.clipboard:
          String? text;
          try {
            text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
          } on PlatformException {
            text = null;
          }
          if (!context.mounted) return;
          await importLinks(text);
        case _AddSource.manual:
          await addManually();
      }
    }

    Future<void> editJson() async {
      final text = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => _ConfigJsonPage(json: doc.encode(), t: t),
        ),
      );
      if (text == null) return;
      final parsed = ConfigDocument.tryParse(text);
      if (parsed == null) return;
      document.value = parsed;
      edits.value++;
      onChanged(parsed.encode());
    }

    bool matches(Map<String, dynamic> item) {
      final q = query.value.trim().toLowerCase();
      if (q.isEmpty) return true;
      return [
        item['tag'],
        item['type'],
        serverAddress(item),
        protocolSummary(item, docs),
      ].whereType<String>().any((v) => v.toLowerCase().contains(q));
    }

    final total = doc.count;
    final theme = Theme.of(context);
    final aurora = BlizzardPresentation.isActive(context);
    final compact = Breakpoint(context).isMobile() || MediaQuery.textScalerOf(context).scale(17) >= 25;
    final searchField = TextField(
      autofocus: true,
      decoration: InputDecoration(
        hintText: s.search,
        isDense: true,
        border: InputBorder.none,
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: IconButton(
          tooltip: t.common.clear,
          onPressed: () {
            searching.value = false;
            query.value = '';
          },
          icon: const Icon(Icons.close_rounded),
        ),
      ),
      onChanged: (value) => query.value = value,
    );
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: aurora
                ? const EdgeInsetsDirectional.fromSTEB(
                    BlizzardMetrics.screenMargin,
                    BlizzardSpacing.s4,
                    BlizzardMetrics.screenMargin,
                    BlizzardSpacing.s8,
                  )
                : const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: searching.value && !compact
                      ? searchField
                      : Semantics(
                          header: true,
                          child: Text(
                            total == 0 ? s.proxies : '${s.proxies} $total',
                            style: aurora ? theme.textTheme.titleLarge : theme.textTheme.titleMedium,
                          ),
                        ),
                ),
                if (total > 4 && !searching.value)
                  IconButton(
                    tooltip: s.search,
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => searching.value = true,
                  ),
                IconButton(tooltip: s.editAsJson, icon: const Icon(Icons.data_object_rounded), onPressed: editJson),
                if ((total > 0 || data.hasError) && compact)
                  IconButton.filledTonal(tooltip: s.addProxy, onPressed: add, icon: const Icon(Icons.add_rounded))
                else if (total > 0 || data.hasError) ...[
                  const Gap(4),
                  FilledButton.tonalIcon(onPressed: add, icon: const Icon(Icons.add_rounded), label: Text(s.addProxy)),
                ],
              ],
            ),
          ),
          if (searching.value && compact)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: searchField),
          Expanded(
            child: switch (data) {
              AsyncError(:final error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(s.loadFailed(error: '$error')),
                ),
              ),
              _ when total == 0 => _EmptyState(onAdd: add, t: t),
              _ => ListView(
                padding: aurora
                    ? const EdgeInsets.fromLTRB(
                        BlizzardMetrics.screenMargin,
                        BlizzardSpacing.s4,
                        BlizzardMetrics.screenMargin,
                        BlizzardSpacing.s24,
                      )
                    : const EdgeInsets.fromLTRB(12, 4, 12, 24),
                children: [
                  for (final kind in ConfigItemKind.values)
                    if (doc.items(kind).isNotEmpty) ...[
                      if (doc.items(ConfigItemKind.endpoint).isNotEmpty && (!aurora || kind == ConfigItemKind.endpoint))
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(8, 12, 8, 6),
                          child: Text(
                            kind == ConfigItemKind.outbound ? s.proxies : s.endpoints,
                            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ),
                      for (final (i, item) in doc.items(kind).indexed)
                        if (matches(item))
                          _ItemCard(
                            key: ObjectKey(item),
                            item: item,
                            docs: docs,
                            t: t,
                            onTap: () => edit(kind, i),
                            onDuplicate: () => duplicate(kind, i),
                            onRemove: () => remove(kind, i),
                          ),
                    ],
                  if (query.value.isNotEmpty && !ConfigItemKind.values.any((kind) => doc.items(kind).any(matches)))
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(s.noMatch(query: query.value), textAlign: TextAlign.center),
                    ),
                ],
              ),
            },
          ),
        ],
      ),
    );
  }
}

/// One proxy: its protocol, name, summary and server, with its actions; a swipe removes it.
class _ItemCard extends StatelessWidget {
  const _ItemCard({
    super.key,
    required this.item,
    required this.docs,
    required this.t,
    required this.onTap,
    required this.onDuplicate,
    required this.onRemove,
  });

  final Map<String, dynamic> item;
  final FieldDocs docs;
  final Translations t;
  final VoidCallback onTap;
  final VoidCallback onDuplicate;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = t.pages.configEditor;
    final type = item['type'] as String? ?? '';
    final info = docs.protocol(type);
    final tag = item['tag'] as String?;
    final address = serverAddress(item);
    final reason = insecureReason(item);
    final aurora = BlizzardPresentation.isActive(context);
    final itemTitle = tag == null || tag.isEmpty ? info.displayName : tag;

    Future<void> showActions() async {
      Future<Object?>? closed;
      final action = await showBlizzardSheet<VoidCallback>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) {
          closed ??= ModalRoute.of(context)?.completed;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BlizzardSpacing.s16,
              BlizzardSpacing.s8,
              BlizzardSpacing.s16,
              BlizzardSpacing.s16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(header: true, child: Text(itemTitle, style: theme.textTheme.headlineSmall)),
                    ),
                    const BlizzardSheetCloseButton(),
                  ],
                ),
                const Gap(BlizzardSpacing.s12),
                BlizzardSettingsPanel(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.edit_outlined),
                      title: Text(t.common.edit),
                      onTap: () => Navigator.of(context).pop(onTap),
                    ),
                    ListTile(
                      leading: const Icon(Icons.copy_rounded),
                      title: Text(s.duplicate),
                      onTap: () => Navigator.of(context).pop(onDuplicate),
                    ),
                    ListTile(
                      leading: Icon(Icons.delete_outline_rounded, color: scheme.error),
                      title: Text(s.remove, style: TextStyle(color: scheme.error)),
                      onTap: () => Navigator.of(context).pop(onRemove),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
      await closed;
      if (context.mounted) action?.call();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Dismissible(
        key: ObjectKey(item),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => onRemove(),
        background: Container(
          alignment: AlignmentDirectional.centerEnd,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(16)),
          child: Icon(Icons.delete_outline_rounded, color: scheme.onErrorContainer),
        ),
        child: Material(
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(aurora ? BlizzardRadii.card : 16),
            side: BorderSide(color: scheme.outlineVariant.withValues(alpha: aurora ? .35 : .5)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: aurora ? showActions : null,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 10),
              child: Row(
                children: [
                  ProtocolAvatar(type: type, label: info.displayName),
                  const Gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          itemTitle,
                          maxLines: aurora ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        const Gap(2),
                        Row(
                          children: [
                            if (reason != null) ...[
                              Tooltip(
                                message: insecureReasonText(t, reason),
                                child: Icon(Icons.lock_open_rounded, size: 14, color: scheme.error),
                              ),
                              const Gap(4),
                            ],
                            Flexible(
                              child: Text(
                                protocolSummary(item, docs),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: reason != null ? scheme.error : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (address != null)
                          Text(
                            address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant.withValues(alpha: .8),
                              fontFamily: 'monospace',
                              fontFamilyFallback: const ['Menlo', 'Consolas'],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (aurora)
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                      icon: const Icon(Icons.more_vert_rounded),
                      onPressed: showActions,
                    )
                  else
                    PopupMenuButton<VoidCallback>(
                      icon: const Icon(Icons.more_vert_rounded),
                      onSelected: (action) => action(),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: onTap,
                          child: ListTile(leading: const Icon(Icons.edit_outlined), title: Text(t.common.edit)),
                        ),
                        PopupMenuItem(
                          value: onDuplicate,
                          child: ListTile(leading: const Icon(Icons.copy_rounded), title: Text(s.duplicate)),
                        ),
                        PopupMenuItem(
                          value: onRemove,
                          child: ListTile(
                            leading: Icon(Icons.delete_outline_rounded, color: scheme.error),
                            title: Text(s.remove, style: TextStyle(color: scheme.error)),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _AddSource { qrCode, clipboard, manual }

/// Where a new proxy comes from: a QR code (where there is a camera to scan with), links in the clipboard, or
/// the protocol picker and its wizard.
class _AddSourceSheet extends StatelessWidget {
  const _AddSourceSheet({required this.canScan, required this.t});

  final bool canScan;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final s = t.pages.configEditor;
    void pick(_AddSource source) => Navigator.of(context).pop(source);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 8),
            child: Text(s.addProxy, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (canScan)
            ListTile(
              key: const ValueKey('add_proxy_qr'),
              leading: const Icon(Icons.qr_code_scanner_rounded),
              title: Text(s.addFromQr),
              onTap: () => pick(_AddSource.qrCode),
            ),
          ListTile(
            key: const ValueKey('add_proxy_clipboard'),
            leading: const Icon(Icons.content_paste_rounded),
            title: Text(s.addFromClipboard),
            onTap: () => pick(_AddSource.clipboard),
          ),
          ListTile(
            key: const ValueKey('add_proxy_manual'),
            leading: const Icon(Icons.tune_rounded),
            title: Text(s.addManually),
            subtitle: Text(s.addManuallyHint),
            onTap: () => pick(_AddSource.manual),
          ),
          const Gap(8),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd, required this.t});

  final VoidCallback onAdd;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = t.pages.configEditor;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(Icons.hub_outlined, size: 36, color: theme.colorScheme.onPrimaryContainer),
              ),
              const Gap(16),
              Text(s.emptyTitle, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
              const Gap(8),
              Text(
                s.emptyBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const Gap(20),
              FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded), label: Text(s.addProxy)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The whole config in the JSON tree and text editor; pops with the edited JSON, or nothing when closed.
class _ConfigJsonPage extends HookWidget {
  const _ConfigJsonPage({required this.json, required this.t});

  final String json;
  final Translations t;

  @override
  Widget build(BuildContext context) {
    final latest = useRef(json);
    final aurora = BlizzardPresentation.isActive(context);
    final title = t.pages.configEditor.jsonTitle;
    final editor = JsonEditor(
      json: json,
      expandedObjects: const ['outbounds', 'endpoints'],
      enableHorizontalScroll: true,
      duration: Duration.zero,
      onChanged: (value) {
        if (value is Map) latest.value = const JsonEncoder.withIndent('  ').convert(value);
      },
    );
    return BlizzardPage(
      appBar: AppBar(
        leading: blizzardToolbarLeading(context),
        centerTitle: false,
        titleSpacing: 8,
        title: aurora ? null : Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        actions: [
          ...blizzardToolbarActions(context, [
            IconButton(
              tooltip: t.common.done,
              onPressed: () => Navigator.of(context).pop(latest.value),
              icon: const Icon(Icons.check_rounded),
            ),
          ]),
          const Gap(12),
        ],
      ),
      body: aurora
          ? SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(
                BlizzardMetrics.screenMargin,
                BlizzardSpacing.s12,
                BlizzardMetrics.screenMargin,
                BlizzardSpacing.s16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EditorHeading(title),
                  Expanded(
                    child: BlizzardSurface(
                      radius: BlizzardRadii.field,
                      child: Material(type: MaterialType.transparency, child: editor),
                    ),
                  ),
                ],
              ),
            )
          : editor,
    );
  }
}
