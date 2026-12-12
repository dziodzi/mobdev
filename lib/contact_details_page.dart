import 'package:material_ui/material_ui.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:intl/intl.dart';

import 'contact_repository.dart';
import 'l10n/generated/app_localizations.dart';

class ContactDetailsPage extends StatefulWidget {
  const ContactDetailsPage({
    super.key,
    required this.contact,
    required this.repository,
  });

  final ContactSummary contact;
  final ContactRepository repository;

  @override
  State<ContactDetailsPage> createState() => _ContactDetailsPageState();
}

class _ContactDetailsPageState extends State<ContactDetailsPage> {
  late Future<Contact?> _details = widget.repository.loadDetails(
    widget.contact.id,
  );

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(strings.details)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: FutureBuilder<Contact?>(
              future: _details,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: strings.loadingDetails,
                    ),
                  );
                }
                final contact = snapshot.data;
                if (contact != null) {
                  return _buildDetails(context, contact, strings);
                }
                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          snapshot.hasError
                              ? strings.detailsError
                              : strings.contactUnavailable,
                          textAlign: TextAlign.center,
                        ),
                        if (snapshot.hasError) ...[
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => setState(() {
                              _details = widget.repository.loadDetails(
                                widget.contact.id,
                              );
                            }),
                            child: Text(strings.retry),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetails(
    BuildContext context,
    Contact contact,
    AppLocalizations strings,
  ) {
    final theme = Theme.of(context);
    final displayName = contact.displayName?.trim();
    final name = [
      displayName,
      widget.contact.name,
      strings.unnamedContact,
    ].whereType<String>().firstWhere((value) => value.isNotEmpty);
    final photo = contact.photo?.thumbnail;
    final sections = <String, Iterable<String?>>{
      strings.phones: contact.phones.map((phone) => phone.number),
      strings.emails: contact.emails.map((email) => email.address),
      strings.nickname: [contact.name?.nickname],
      strings.organizations: contact.organizations.map(
        (organization) => _join([
          organization.name,
          organization.jobTitle,
          organization.departmentName,
          organization.officeLocation,
          organization.jobDescription,
        ], ' · '),
      ),
      strings.addresses: contact.addresses.map(
        (address) => address.formatted?.trim().isNotEmpty == true
            ? address.formatted
            : _join([
                address.street,
                address.city,
                address.state,
                address.postalCode,
                address.country,
              ], ', '),
      ),
      strings.websites: contact.websites.map((website) => website.url),
      strings.events: contact.events.map((event) => _eventText(event, strings)),
      strings.relationships: contact.relations.map((relation) => relation.name),
      strings.profiles: contact.socialMedias.map((profile) => profile.username),
      strings.notes: contact.notes.map((note) => note.note),
    };
    final fields = <Widget>[];
    for (final section in sections.entries) {
      final values = section.value
          .whereType<String>()
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList();
      if (values.isEmpty) continue;
      fields.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                section.key,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              for (final value in values)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(value, style: theme.textTheme.bodyLarge),
                ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      children: [
        Center(
          child: CircleAvatar(
            radius: 36,
            backgroundColor: theme.colorScheme.secondaryContainer,
            foregroundColor: theme.colorScheme.onSecondaryContainer,
            foregroundImage: photo == null ? null : MemoryImage(photo),
            onForegroundImageError: photo == null ? null : (_, _) {},
            child: const Icon(Icons.person_outline, size: 36),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 28),
          child: Text(
            name,
            style: theme.textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
        ),
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: fields.isEmpty
                ? [Text(strings.noDetails, textAlign: TextAlign.center)]
                : fields,
          ),
        ),
      ],
    );
  }

  String _join(List<String?> parts, String separator) => parts
      .whereType<String>()
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .join(separator);

  String _eventText(Event event, AppLocalizations strings) {
    final date = DateTime(event.year ?? 2000, event.month, event.day);
    final format = event.year == null
        ? DateFormat.MMMMd(strings.localeName)
        : DateFormat.yMMMMd(strings.localeName);
    final label = switch (event.label.label) {
      EventLabel.birthday => strings.birthday,
      EventLabel.anniversary => strings.anniversary,
      _ => event.label.customLabel,
    };
    return _join([label, format.format(date)], ' · ');
  }
}
