import 'package:material_ui/material_ui.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

import 'contact_details_page.dart';
import 'contact_repository.dart';
import 'l10n/generated/app_localizations.dart';

enum _Screen { loading, accessRequired, ready, error }

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key, required this.repository});

  final ContactRepository repository;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> with RestorationMixin {
  final _search = RestorableTextEditingController();
  final _ascending = RestorableBool(true);

  late final AppLifecycleListener _lifecycle;
  _Screen _screen = _Screen.loading;
  PermissionStatus? _permission;
  List<ContactSummary> _contacts = [];
  Future<void>? _syncInProgress;
  bool _wasHidden = false;
  bool _returningFromSettings = false;
  MaterialPageRoute<void>? _detailsRoute;
  String? _detailsId;

  @override
  String get restorationId => 'contact-list';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_search, 'search');
    registerForRestoration(_ascending, 'ascending');
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycleChange);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync(requestOnFirstLaunch: true);
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _search.dispose();
    _ascending.dispose();
    super.dispose();
  }

  Future<void> _onLifecycleChange(AppLifecycleState state) async {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _wasHidden = true;
    }
    if (state != AppLifecycleState.resumed) return;

    final refreshLimitedAccess = _wasHidden || _returningFromSettings;
    _wasHidden = false;
    _returningFromSettings = false;
    await _syncInProgress;
    if (mounted) await _sync(refreshLimitedAccess: refreshLimitedAccess);
  }

  Future<void> _sync({
    bool requestOnFirstLaunch = false,
    bool request = false,
    bool retry = false,
    bool refreshLimitedAccess = false,
  }) async {
    if (_syncInProgress != null) return;
    final update = _checkAndLoad(
      requestOnFirstLaunch: requestOnFirstLaunch,
      request: request,
      retry: retry,
      refreshLimitedAccess: refreshLimitedAccess,
    );
    _syncInProgress = update;
    try {
      await update;
    } finally {
      _syncInProgress = null;
    }
  }

  Future<PermissionStatus> _checkAccess() async {
    final status = await widget.repository.checkAccess();
    // Android also reports notDetermined when prompts have been disabled.
    if (status == PermissionStatus.notDetermined &&
        _permission == PermissionStatus.permanentlyDenied) {
      return PermissionStatus.permanentlyDenied;
    }
    return status;
  }

  Future<void> _checkAndLoad({
    required bool requestOnFirstLaunch,
    required bool request,
    required bool retry,
    required bool refreshLimitedAccess,
  }) async {
    final previous = _permission;
    PermissionStatus? permission;
    try {
      permission = await _checkAccess();
      if (!mounted) return;
      if ((request && permission.canRequest) ||
          (requestOnFirstLaunch &&
              permission == PermissionStatus.notDetermined)) {
        setState(() => _screen = _Screen.loading);
        permission = await widget.repository.requestAccess();
        if (!mounted) return;
      }

      _permission = permission;
      if (!permission.canRead) {
        _showAccessRequired();
        return;
      }

      final shouldLoad =
          previous != permission ||
          _screen == _Screen.loading ||
          retry ||
          (refreshLimitedAccess && permission == PermissionStatus.limited);
      if (!shouldLoad) return;

      if (permission == PermissionStatus.limited && previous != permission) {
        _closeDetails();
        _contacts = [];
      }
      if (_screen != _Screen.ready || previous != permission || retry) {
        setState(() => _screen = _Screen.loading);
      }
      final contacts = await widget.repository.loadContacts();
      if (!mounted) return;
      if (_detailsId != null &&
          !contacts.any((contact) => contact.id == _detailsId)) {
        _closeDetails();
      }
      setState(() {
        _contacts = contacts;
        _screen = _Screen.ready;
      });
    } catch (_) {
      if (!mounted) return;
      if (permission?.canRead ?? false) {
        try {
          _permission = await _checkAccess();
        } catch (_) {
          _permission = null;
        }
        if (!mounted) return;
        if (_permission?.canRead == false) {
          _showAccessRequired();
          return;
        }
      }
      _closeDetails();
      setState(() {
        _contacts = [];
        _screen = _Screen.error;
      });
    }
  }

  void _showAccessRequired() {
    _closeDetails();
    setState(() {
      _contacts = [];
      _screen = _Screen.accessRequired;
    });
  }

  Future<void> _openSettings() async {
    _returningFromSettings = true;
    try {
      await widget.repository.openSettings();
    } catch (_) {
      _returningFromSettings = false;
      if (!mounted) return;
      final strings = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(strings.settingsError)));
    }
  }

  Future<void> _openDetails(ContactSummary contact) async {
    if (_detailsRoute != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final route = MaterialPageRoute<void>(
      builder: (context) =>
          ContactDetailsPage(contact: contact, repository: widget.repository),
    );
    _detailsRoute = route;
    _detailsId = contact.id;
    await Navigator.of(context).push(route);
    if (_detailsRoute == route) {
      _detailsRoute = null;
      _detailsId = null;
    }
  }

  void _closeDetails() {
    final route = _detailsRoute;
    _detailsRoute = null;
    _detailsId = null;
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(strings.contacts)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: switch (_screen) {
              _Screen.ready => _buildList(strings),
              _Screen.loading => _statusView(
                CircularProgressIndicator(
                  semanticsLabel: strings.loadingContacts,
                ),
              ),
              _Screen.accessRequired => _buildAccessRequired(strings),
              _Screen.error => _statusView(
                _Status(
                  icon: Icons.error_outline,
                  title: strings.readError,
                  action: FilledButton(
                    onPressed: () => _sync(retry: true),
                    child: Text(strings.retry),
                  ),
                ),
              ),
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAccessRequired(AppLocalizations strings) {
    final canRequest = _permission?.canRequest ?? true;
    return _statusView(
      _Status(
        icon: Icons.lock_outline,
        title: strings.accessRequired,
        description: canRequest
            ? strings.accessDescription
            : strings.settingsDescription,
        action: FilledButton(
          onPressed: canRequest ? () => _sync(request: true) : _openSettings,
          child: Text(
            canRequest ? strings.requestAccess : strings.openSettings,
          ),
        ),
      ),
    );
  }

  Widget _statusView(Widget child) => CustomScrollView(
    slivers: [
      SliverFillRemaining(hasScrollBody: false, child: Center(child: child)),
    ],
  );

  Widget _buildList(AppLocalizations strings) {
    final query = ContactSummary.normalizeName(_search.value.text);
    final ordered = _ascending.value ? _contacts : _contacts.reversed;
    final visible = ordered
        .where((item) => item.searchName.contains(query))
        .toList();
    final theme = Theme.of(context);

    return CustomScrollView(
      key: const PageStorageKey('contact-list'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _search.value,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: strings.searchHint,
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
                suffixIcon: _search.value.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: strings.clearSearch,
                        onPressed: () => setState(_search.value.clear),
                        icon: const Icon(Icons.clear),
                      ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      strings.results(visible.length),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<bool>(
                  tooltip: strings.sortByName,
                  initialValue: _ascending.value,
                  onSelected: (ascending) =>
                      setState(() => _ascending.value = ascending),
                  itemBuilder: (context) => [
                    PopupMenuItem(value: true, child: Text(strings.ascending)),
                    PopupMenuItem(
                      value: false,
                      child: Text(strings.descending),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.sort, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          _ascending.value
                              ? strings.ascending
                              : strings.descending,
                        ),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (visible.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: _Status(
                icon: query.isEmpty
                    ? Icons.contacts_outlined
                    : Icons.search_off,
                title: switch ((query.isEmpty, _permission)) {
                  (false, _) => strings.emptySearch,
                  (true, PermissionStatus.limited) =>
                    strings.emptyLimitedContacts,
                  _ => strings.emptyContacts,
                },
                action: _permission == PermissionStatus.limited && query.isEmpty
                    ? OutlinedButton(
                        onPressed: _openSettings,
                        child: Text(strings.openSettings),
                      )
                    : null,
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final contact = visible[index];
              final name = contact.name.isEmpty
                  ? strings.unnamedContact
                  : contact.name;
              return ListTile(
                key: ValueKey(contact.id),
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: CircleAvatar(
                  backgroundColor: theme.colorScheme.secondaryContainer,
                  foregroundColor: theme.colorScheme.onSecondaryContainer,
                  child: contact.name.isEmpty
                      ? const Icon(Icons.person_outline)
                      : Text(contact.name.characters.first.toUpperCase()),
                ),
                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  contact.phone ?? strings.noPhone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (contact.hasEmail)
                      Tooltip(
                        message: strings.hasEmail,
                        child: Icon(
                          Icons.mail_outline,
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right, size: 20),
                  ],
                ),
                onTap: () => _openDetails(contact),
              );
            },
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({
    required this.icon,
    required this.title,
    this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          if (description case final description?) ...[
            const SizedBox(height: 8),
            Text(description, textAlign: TextAlign.center),
          ],
          if (action case final action?) ...[
            const SizedBox(height: 20),
            action,
          ],
        ],
      ),
    );
  }
}
