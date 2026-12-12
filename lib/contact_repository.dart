import 'package:flutter_contacts/flutter_contacts.dart';

extension ContactAccess on PermissionStatus {
  bool get canRead => switch (this) {
    PermissionStatus.granted || PermissionStatus.limited => true,
    _ => false,
  };

  bool get canRequest => switch (this) {
    PermissionStatus.notDetermined || PermissionStatus.denied => true,
    _ => false,
  };
}

class ContactRepository {
  const ContactRepository();

  Future<PermissionStatus> checkAccess() =>
      FlutterContacts.permissions.check(PermissionType.read);

  Future<PermissionStatus> requestAccess() =>
      FlutterContacts.permissions.request(PermissionType.read);

  Future<void> openSettings() => FlutterContacts.permissions.openSettings();

  Future<List<ContactSummary>> loadContacts() async {
    final contacts = await FlutterContacts.getAll(
      properties: {ContactProperty.phone, ContactProperty.email},
    );
    final summaries = [
      for (final contact in contacts)
        if (contact.id case final String id) ContactSummary.from(contact, id),
    ];
    summaries.sort((first, second) {
      final order = first.searchName.compareTo(second.searchName);
      return order != 0 ? order : first.id.compareTo(second.id);
    });
    return summaries;
  }

  Future<Contact?> loadDetails(String id) => FlutterContacts.get(
    id,
    properties: {
      ContactProperty.name,
      ContactProperty.phone,
      ContactProperty.email,
      ContactProperty.address,
      ContactProperty.organization,
      ContactProperty.website,
      ContactProperty.event,
      ContactProperty.relation,
      ContactProperty.socialMedia,
      ContactProperty.note,
      ContactProperty.photoThumbnail,
    },
  );
}

class ContactSummary {
  ContactSummary.from(Contact contact, this.id)
    : name = contact.displayName?.trim() ?? '',
      phone = _primaryPhone(contact.phones),
      hasEmail = contact.emails.any(
        (email) => email.address.trim().isNotEmpty,
      ) {
    searchName = normalizeName(name);
  }

  final String id;
  final String name;
  final String? phone;
  final bool hasEmail;
  late final String searchName;

  static final _spaces = RegExp(r'\s+');

  static String normalizeName(String value) =>
      value.trim().toLowerCase().replaceAll('ё', 'е').replaceAll(_spaces, ' ');

  static String? _primaryPhone(List<Phone> phones) {
    String? first;
    for (final phone in phones) {
      final number = phone.number.trim();
      if (number.isEmpty) continue;
      if (phone.isPrimary == true) return number;
      first ??= number;
    }
    return first;
  }
}
