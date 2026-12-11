import 'package:contacts_lab2/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const contacts = [
    Contact(id: '1', name: 'Борис', phones: [], emails: [], details: []),
    Contact(id: '2', name: 'Анна', phones: [], emails: [], details: []),
    Contact(id: '3', name: 'анастасия', phones: [], emails: [], details: []),
  ];

  test('search is case insensitive and sorting works in both directions', () {
    expect(filterAndSortContacts(contacts, 'АН', true).map((c) => c.name), [
      'анастасия',
      'Анна',
    ]);
    expect(filterAndSortContacts(contacts, '', false).map((c) => c.name), [
      'Борис',
      'Анна',
      'анастасия',
    ]);
    expect(filterAndSortContacts(contacts, 'нет', true), isEmpty);
  });
}
