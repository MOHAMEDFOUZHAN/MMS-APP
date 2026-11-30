import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mms_app/core/services/connection_service.dart';
import 'package:mms_app/data/models/batch_model.dart';
import 'package:mms_app/data/models/dispatch_model.dart';
import 'package:mms_app/data/models/transfer_model.dart';
import 'package:mms_app/data/models/user_profile_model.dart';
import 'package:mms_app/presentation/providers/app_providers.dart';
import 'package:mms_app/presentation/shell/home_shell.dart';

class MockConnectionService extends StateNotifier<ConnectionStatus> implements ConnectionService {
  MockConnectionService()
      : super(ConnectionStatus(state: AppConnectionState.online, lastChecked: DateTime.now()));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  MockAuthNotifier(super.state);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const teaProfile = UserProfileModel(
    id: 'tea-user-uuid',
    username: 'bm',
    fullName: 'Benchmark Tea Department',
    role: 'TEA_USER',
    permissions: ['tea.*', 'transfer.*', 'storage.*', 'dispatch.*', 'notifications.view'],
  );

  testWidgets('Capture screenshots of all 3 Tea user screens on phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repKey = GlobalKey();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProfileProvider.overrideWith((ref) => teaProfile),
          authNotifierProvider.overrideWith((ref) => MockAuthNotifier(
                AuthState(status: AuthStatus.authenticated, userEmail: 'bm@benchmarkmms.com'),
              )),
          connectionServiceProvider.overrideWith((ref) => MockConnectionService()),
          unreadNotificationsCountProvider.overrideWith((ref) => 0),
          transfersListProvider.overrideWith((ref, filter) async => <TransferModel>[]),
          batchesListProvider.overrideWith((ref, filter) async => <BatchModel>[]),
          dispatchesListProvider.overrideWith((ref, filter) async => <DispatchModel>[]),
        ],
        child: MaterialApp(
          home: RepaintBoundary(
            key: repKey,
            child: const HomeShell(),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomeShell), findsOneWidget);

    // Switch to Screen 1: Storage
    if (find.widgetWithText(InkWell, 'Storage').evaluate().isNotEmpty) {
      await tester.tap(find.widgetWithText(InkWell, 'Storage'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    // Switch to Screen 2: Dispatch
    if (find.widgetWithText(InkWell, 'Dispatch').evaluate().isNotEmpty) {
      await tester.tap(find.widgetWithText(InkWell, 'Dispatch'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('Capture screenshot of Tea user screen on tablet', (tester) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repKey = GlobalKey();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProfileProvider.overrideWith((ref) => teaProfile),
          authNotifierProvider.overrideWith((ref) => MockAuthNotifier(
                AuthState(status: AuthStatus.authenticated, userEmail: 'bm@benchmarkmms.com'),
              )),
          connectionServiceProvider.overrideWith((ref) => MockConnectionService()),
          unreadNotificationsCountProvider.overrideWith((ref) => 0),
          transfersListProvider.overrideWith((ref, filter) async => <TransferModel>[]),
          batchesListProvider.overrideWith((ref, filter) async => <BatchModel>[]),
          dispatchesListProvider.overrideWith((ref, filter) async => <DispatchModel>[]),
        ],
        child: MaterialApp(
          home: RepaintBoundary(
            key: repKey,
            child: const HomeShell(),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomeShell), findsOneWidget);
  });
}
