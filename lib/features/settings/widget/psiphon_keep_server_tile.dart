import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The switch of `psiphon-keep-server`: every Psiphon, the chain hop or the profile's own, waits
/// longer for the server of its last tunnel, so the exit IP stays the same after a reconnect.
class PsiphonKeepServerTile extends ConsumerWidget {
  const PsiphonKeepServerTile({super.key, this.descriptionBelow = false});

  final bool descriptionBelow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final psiphon = t.pages.settings.chain.psiphon;
    final theme = Theme.of(context);
    final tile = SwitchListTile.adaptive(
      title: Text(psiphon.keepServer),
      subtitle: descriptionBelow ? null : Text(psiphon.keepServerMsg),
      secondary: const Icon(Icons.push_pin_rounded),
      value: ref.watch(ConfigOptions.psiphonKeepServer),
      onChanged: ref.read(ConfigOptions.psiphonKeepServer.notifier).update,
    );
    if (!descriptionBelow) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 12, 12),
          child: Text(
            psiphon.keepServerMsg,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
