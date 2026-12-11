import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;

import 'generated/app_localizations.dart';

void main() => runApp(const ContactsApp());

class Contact {
  const Contact({
    required this.id,
    required this.name,
    required this.phones,
    required this.emails,
    required this.details,
  });

  final String id;
  final String name;
  final List<String> phones;
  final List<String> emails;
  final List<ContactDetail> details;

  factory Contact.fromMap(Map<Object?, Object?> data) {
    return Contact(
      id: data['id'] as String,
      name: data['name'] as String,
      phones: (data['phones'] as List<Object?>).cast<String>(),
      emails: (data['emails'] as List<Object?>).cast<String>(),
      details: (data['details'] as List<Object?>)
          .map((item) => ContactDetail.fromMap(item as Map<Object?, Object?>))
          .toList(),
    );
  }
}

class ContactDetail {
  const ContactDetail({required this.kind, required this.value});

  final String kind;
  final String value;

  factory ContactDetail.fromMap(Map<Object?, Object?> data) => ContactDetail(
    kind: data['kind'] as String,
    value: data['value'] as String,
  );
}

List<Contact> filterAndSortContacts(
  List<Contact> contacts,
  String query,
  bool ascending,
) {
  final needle = query.trim().toLowerCase();
  final result = contacts
      .where((contact) => contact.name.toLowerCase().contains(needle))
      .toList();
  result.sort((a, b) {
    final order = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    final stableOrder = order == 0 ? a.id.compareTo(b.id) : order;
    return ascending ? stableOrder : -stableOrder;
  });
  return result;
}

class ContactsPlatform {
  static const _channel = MethodChannel(
    'io.github.namil27.contacts_lab2/contacts',
  );

  Future<String> permissionStatus() async =>
      await _channel.invokeMethod<String>('permissionStatus') ?? 'notRequested';

  Future<String> requestPermission() async =>
      await _channel.invokeMethod<String>('requestPermission') ?? 'denied';

  Future<List<Contact>> readContacts() async {
    final data = await _channel.invokeListMethod<Object?>('readContacts');
    return (data ?? const <Object?>[])
        .map((item) => Contact.fromMap(item as Map<Object?, Object?>))
        .toList(growable: false);
  }

  Future<void> openSettings() => _channel.invokeMethod<void>('openSettings');
}

class ContactsApp extends StatelessWidget {
  const ContactsApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF255E94)),
      useMaterial3: true,
    ),
    home: const ContactsPage(),
  );
}

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage>
    with WidgetsBindingObserver {
  final _platform = ContactsPlatform();
  final _searchController = TextEditingController();
  List<Contact>? _contacts;
  String _permission = 'notRequested';
  bool _loading = true;
  bool _error = false;
  bool _ascending = true;
  bool _requestInProgress = false;
  int _readGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_requestInProgress) {
      _checkPermission();
    }
  }

  Future<void> _checkPermission() async {
    try {
      final status = await _platform.permissionStatus();
      if (!mounted) return;
      if (status != 'granted') {
        _readGeneration++;
        setState(() {
          _permission = status;
          _contacts = null;
          _loading = false;
          _error = false;
        });
        return;
      }
      final needRead = _permission != 'granted' || _contacts == null;
      setState(() {
        _permission = status;
        _loading = needRead;
      });
      if (needRead) await _loadContacts();
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  Future<void> _requestPermission() async {
    if (_requestInProgress) return;
    _requestInProgress = true;
    setState(() => _loading = true);
    try {
      final status = await _platform.requestPermission();
      if (!mounted) return;
      setState(() {
        _permission = status;
        _loading = status == 'granted';
        _error = false;
      });
      if (status == 'granted') await _loadContacts();
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    } finally {
      _requestInProgress = false;
    }
  }

  Future<void> _loadContacts() async {
    final generation = ++_readGeneration;
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final contacts = await _platform.readContacts();
      if (!mounted || generation != _readGeneration) return;
      setState(() {
        _contacts = contacts;
        _loading = false;
      });
    } on PlatformException catch (error) {
      if (!mounted || generation != _readGeneration) return;
      if (error.code == 'permission_denied') {
        await _checkPermission();
      } else {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _refresh() async {
    if (_permission == 'granted') {
      await _loadContacts();
    } else {
      await _checkPermission();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final contacts = _contacts;
    final visible = contacts == null
        ? const <Contact>[]
        : filterAndSortContacts(contacts, _searchController.text, _ascending);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.appTitle),
        actions: [
          if (_permission == 'granted' && !_loading)
            IconButton(
              tooltip: strings.refresh,
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? Center(
                child: CircularProgressIndicator(
                  semanticsLabel: strings.loading,
                ),
              )
            : _error
            ? _statusPanel(
                icon: Icons.error_outline,
                message: strings.readError,
                button: strings.retry,
                onPressed: _checkPermission,
              )
            : _permission != 'granted'
            ? _permissionPanel(strings)
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: strings.searchHint,
                        border: const OutlineInputBorder(),
                        suffixIcon: _searchController.text.isEmpty
                            ? null
                            : IconButton(
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {});
                                },
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(strings.foundCount(visible.length)),
                        ),
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _ascending = !_ascending),
                          icon: Icon(
                            _ascending
                                ? Icons.arrow_downward
                                : Icons.arrow_upward,
                          ),
                          label: Text(
                            _ascending
                                ? strings.sortAscending
                                : strings.sortDescending,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: visible.isEmpty
                        ? Center(
                            child: Text(
                              contacts!.isEmpty
                                  ? strings.emptyContacts
                                  : strings.emptySearch,
                              textAlign: TextAlign.center,
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _refresh,
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final contact = visible[index];
                                return ListTile(
                                  key: ValueKey(contact.id),
                                  leading: CircleAvatar(
                                    child: Text(
                                      contact.name.isEmpty
                                          ? '?'
                                          : contact.name.characters.first
                                                .toUpperCase(),
                                    ),
                                  ),
                                  title: Text(
                                    contact.name.isEmpty
                                        ? strings.noName
                                        : contact.name,
                                  ),
                                  subtitle: Text(
                                    contact.phones.isEmpty
                                        ? strings.noPhone
                                        : contact.phones.first,
                                  ),
                                  trailing: contact.emails.isEmpty
                                      ? const Icon(Icons.chevron_right)
                                      : Tooltip(
                                          message: strings.hasEmail,
                                          child: const Icon(
                                            Icons.alternate_email,
                                          ),
                                        ),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          ContactDetailsPage(contact: contact),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _permissionPanel(AppLocalizations strings) {
    final permanentlyDenied = _permission == 'permanentlyDenied';
    return _statusPanel(
      icon: Icons.contact_page_outlined,
      message: _permission == 'notRequested'
          ? strings.permissionDescription
          : strings.permissionDenied,
      button: permanentlyDenied
          ? strings.openSettings
          : strings.requestPermission,
      onPressed: permanentlyDenied
          ? _platform.openSettings
          : _requestPermission,
    );
  }

  Widget _statusPanel({
    required IconData icon,
    required String message,
    required String button,
    required VoidCallback onPressed,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onPressed, child: Text(button)),
        ],
      ),
    ),
  );
}

class ContactDetailsPage extends StatelessWidget {
  const ContactDetailsPage({required this.contact, super.key});

  final Contact contact;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    String detailLabel(String kind) => switch (kind) {
      'organization' => strings.organization,
      'department' => strings.department,
      'jobTitle' => strings.jobTitle,
      'address' => strings.address,
      'birthday' => strings.birthday,
      'note' => strings.note,
      'website' => strings.website,
      _ => kind,
    };

    return Scaffold(
      appBar: AppBar(title: Text(strings.detailsTitle)),
      body: SafeArea(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                contact.name.isEmpty ? strings.noName : contact.name,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            if (contact.phones.isNotEmpty) ...[
              _sectionTitle(context, strings.phones),
              for (final phone in contact.phones)
                ListTile(leading: const Icon(Icons.phone), title: Text(phone)),
            ],
            if (contact.emails.isNotEmpty) ...[
              _sectionTitle(context, strings.emails),
              for (final email in contact.emails)
                ListTile(
                  leading: const Icon(Icons.email_outlined),
                  title: Text(email),
                ),
            ],
            if (contact.details.isNotEmpty) ...[
              _sectionTitle(context, strings.moreInformation),
              for (final detail in contact.details)
                ListTile(
                  title: Text(detailLabel(detail.kind)),
                  subtitle: Text(detail.value),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}
