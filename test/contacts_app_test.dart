import 'package:device_contacts/contact_repository.dart';
import 'package:device_contacts/main.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const zoe = Contact(
  id: 'zoe',
  displayName: 'Zoë Rivers',
  phones: [
    Phone(number: '+1 555 0100'),
    Phone(number: '+1 555 0101', isPrimary: true),
  ],
  emails: [Email(address: 'zoe@example.test')],
  organizations: [Organization(name: 'Local Library')],
  events: [Event(month: 2, day: 29, label: Label(EventLabel.birthday))],
);

const elena = Contact(id: 'elena', displayName: 'Алёна Орлова');

class FakeContactRepository extends ContactRepository {
  PermissionStatus permission = PermissionStatus.granted;
  PermissionStatus response = PermissionStatus.granted;
  List<Contact> contacts = [zoe, elena];
  int requests = 0;
  int visitsToSettings = 0;
  int listReads = 0;
  int detailReads = 0;
  bool failLoading = false;

  @override
  Future<PermissionStatus> checkAccess() async => permission;

  @override
  Future<PermissionStatus> requestAccess() async {
    requests++;
    return permission = response;
  }

  @override
  Future<void> openSettings() async => visitsToSettings++;

  @override
  Future<List<ContactSummary>> loadContacts() async {
    listReads++;
    if (failLoading) throw StateError('Address book unavailable');
    return [
      for (final contact in contacts) ContactSummary.from(contact, contact.id!),
    ];
  }

  @override
  Future<Contact?> loadDetails(String id) async {
    detailReads++;
    return contacts.where((contact) => contact.id == id).firstOrNull;
  }
}

Future<void> returnFromBackground(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('denial, repeated request, and permission granted in settings', (
    tester,
  ) async {
    final repository = FakeContactRepository()
      ..permission = PermissionStatus.notDetermined
      ..response = PermissionStatus.denied
      ..contacts = [];

    await tester.pumpWidget(ContactsApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Contacts access is off'), findsOneWidget);
    expect(repository.requests, 1);
    expect(repository.listReads, 0);

    repository.response = PermissionStatus.permanentlyDenied;
    await tester.tap(find.text('Request access'));
    await tester.pumpAndSettle();
    expect(repository.requests, 2);
    expect(find.text('Open settings'), findsOneWidget);

    repository.permission = PermissionStatus.notDetermined;
    await returnFromBackground(tester);
    expect(find.text('Open settings'), findsOneWidget);

    await tester.tap(find.text('Open settings'));
    expect(repository.visitsToSettings, 1);
    repository.permission = PermissionStatus.granted;
    await returnFromBackground(tester);
    expect(find.text('Your address book is empty'), findsOneWidget);
    expect(find.text('Found: 0'), findsOneWidget);
    expect(repository.listReads, 1);

    repository.permission = PermissionStatus.denied;
    await returnFromBackground(tester);
    expect(find.text('Contacts access is off'), findsOneWidget);
    expect(repository.listReads, 1);
  });

  testWidgets('search and sort survive rotation and opening details', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repository = FakeContactRepository();

    await tester.pumpWidget(ContactsApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Found: 2'), findsOneWidget);
    expect(find.text('+1 555 0101'), findsOneWidget);
    expect(find.byTooltip('Email available'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Zoë Rivers')).dy,
      lessThan(tester.getTopLeft(find.text('Алёна Орлова')).dy),
    );

    await tester.tap(find.text('A–Z'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Z–A'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Алёна Орлова')).dy,
      lessThan(tester.getTopLeft(find.text('Zoë Rivers')).dy),
    );

    await tester.enterText(find.byType(TextField), 'АЛЕНА');
    await tester.pumpAndSettle();
    expect(find.text('Found: 1'), findsOneWidget);
    expect(find.text('No phone number'), findsOneWidget);
    expect(find.text('Zoë Rivers'), findsNothing);

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(find.text('АЛЕНА'), findsOneWidget);
    expect(find.text('Z–A'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'no match');
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Zoë Rivers'));
    await tester.pumpAndSettle();
    expect(find.text('+1 555 0100'), findsOneWidget);
    expect(find.text('+1 555 0101'), findsOneWidget);
    expect(find.text('zoe@example.test'), findsOneWidget);
    final organization = find.text('Local Library');
    await tester.scrollUntilVisible(organization, 120);
    expect(organization, findsOneWidget);
    await tester.scrollUntilVisible(find.text('Birthday · February 29'), 120);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Z–A'), findsOneWidget);
    expect(repository.listReads, 1);
    expect(repository.detailReads, 1);

    await tester.enterText(find.byType(TextField), 'Zoë');
    await tester.pumpAndSettle();
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(find.text('Zoë'), findsOneWidget);
    expect(find.text('Z–A'), findsOneWidget);
    expect(find.text('Found: 1'), findsOneWidget);
  });

  testWidgets('read error retries and revoked access closes the detail view', (
    tester,
  ) async {
    final repository = FakeContactRepository()..failLoading = true;

    await tester.pumpWidget(ContactsApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't read contacts"), findsOneWidget);

    repository.failLoading = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zoë Rivers'));
    await tester.pumpAndSettle();
    expect(find.text('Contact details'), findsOneWidget);

    repository.permission = PermissionStatus.permanentlyDenied;
    await returnFromBackground(tester);
    expect(find.text('Contact details'), findsNothing);
    expect(find.text('Open settings'), findsOneWidget);
    expect(repository.listReads, 2);
  });

  testWidgets('limited access refreshes shared records on return', (
    tester,
  ) async {
    final repository = FakeContactRepository()
      ..permission = PermissionStatus.limited;
    await tester.pumpWidget(ContactsApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Found: 2'), findsOneWidget);

    await tester.tap(find.text('Zoë Rivers'));
    await tester.pumpAndSettle();
    repository.contacts = [];
    await returnFromBackground(tester);
    expect(find.text('Contact details'), findsNothing);
    expect(find.text('No shared contacts'), findsOneWidget);
    expect(repository.listReads, 2);
  });
}
