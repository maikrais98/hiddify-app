part of 'simple_subscription_page.dart';

class _StatsManagement extends HookConsumerWidget {
  const _StatsManagement({
    super.key,
    required this.profile,
    required this.style,
    required this.updateResult,
    required this.onRefresh,
  });

  final ProfileEntity profile;
  final _StatsStyle style;
  final bool? updateResult;
  final ValueChanged<RemoteProfileEntity> onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.pages.profiles.cabinet;
    final openingLink = useState(false);
    final linkFailed = useState(false);
    final remote = switch (profile) {
      final RemoteProfileEntity value => value,
      _ => null,
    };
    final updateProvider = updateProfileNotifierProvider(profile.id);
    final updating = remote != null && ref.watch(updateProvider).isLoading;
    final bulkRunning = remote != null && ref.watch(profilesUpdateRunProvider.select((run) => run?.finished == false));

    Future<void> open(Uri uri) async {
      if (openingLink.value) return;
      openingLink.value = true;
      linkFailed.value = false;
      final dialogs = ref.read(dialogNotifierProvider.notifier);
      final links = t.components.subscriptionInfo;
      try {
        final confirmed = TrustedLinks.isTrusted(uri.toString())
            ? await dialogs.showConfirmation(
                title: links.openLinkTitle,
                message: uri.host,
                positiveBtnTxt: links.openLinkAction,
              )
            : await dialogs.showUnknownDomainsWarning(url: uri.host);
        if (!confirmed || !context.mounted) return;
        final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (context.mounted) linkFailed.value = !opened;
      } on Exception {
        if (context.mounted) linkFailed.value = true;
      } finally {
        if (context.mounted) openingLink.value = false;
      }
    }

    final site = cabinetProviderDestination(remote?.webPageUrl, subscriptionUrl: remote?.url ?? '');
    final support = cabinetProviderDestination(remote?.supportUrl, subscriptionUrl: remote?.url ?? '');
    final divider = Divider(height: 1, indent: 16, endIndent: 16, color: style.separator);
    return Material(
      color: style.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: style.separator),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: const ValueKey('subscription_cabinet_management'),
        maintainState: true,
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: _StatsStyle.ink,
        collapsedIconColor: _StatsStyle.muted,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        title: Text(text.management, style: style.label),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (remote != null && remote.url.trim().isNotEmpty) ...[
            divider,
            ListTile(
              minTileHeight: 52,
              tileColor: Colors.transparent,
              shape: const RoundedRectangleBorder(),
              leading: updating
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: style.design.accent),
                    )
                  : const Icon(Icons.refresh_rounded, color: _StatsStyle.muted),
              title: Semantics(
                liveRegion: true,
                child: Text(
                  updating ? text.updating : text.update,
                  style: updating || bulkRunning ? style.caption : style.label,
                ),
              ),
              onTap: updating || bulkRunning ? null : () => onRefresh(remote),
            ),
            if (updateResult != null && !updating)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        updateResult! ? text.updated : text.refreshFailedTitle,
                        style: style.label.copyWith(color: updateResult! ? _StatsStyle.available : _StatsStyle.warning),
                      ),
                      if (!updateResult!) Text(text.updateFailed, style: style.caption),
                    ],
                  ),
                ),
              ),
          ],
          divider,
          _StatsAction(
            style: style,
            label: text.deviceSettings,
            icon: Icons.devices_rounded,
            onTap: () {
              final page = InheritedTheme.captureAll(context, const SubscriptionPage());
              Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(builder: (_) => page));
            },
          ),
          for (final (label, uri) in [
            if (site != null) (text.providerSite, site),
            if (support != null) (t.components.subscriptionInfo.support, support),
          ]) ...[
            divider,
            _StatsAction(
              style: style,
              label: label,
              detail: uri.host,
              icon: Icons.open_in_new_rounded,
              onTap: openingLink.value ? null : () => open(uri),
            ),
          ],
          if (linkFailed.value)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Semantics(liveRegion: true, child: Text(text.openFailed, style: style.caption)),
            ),
        ],
      ),
    );
  }
}

class _StatsAction extends StatelessWidget {
  const _StatsAction({required this.style, required this.label, required this.icon, required this.onTap, this.detail});

  final _StatsStyle style;
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final String? detail;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 52,
    tileColor: Colors.transparent,
    shape: const RoundedRectangleBorder(),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    leading: Icon(icon, color: _StatsStyle.muted),
    title: Text(label, style: style.label),
    subtitle: detail == null ? null : Text(detail!, style: style.caption),
    trailing: const Icon(Icons.chevron_right_rounded, color: _StatsStyle.muted),
    onTap: onTap,
  );
}
