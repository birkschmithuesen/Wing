import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wing/core/services/app_preferences.dart';
import 'package:wing/core/services/connection_manager.dart';
import 'package:wing/core/services/native_notification_sink.dart';
import 'package:wing/main.dart';

import '../profile_connection_identity_test.dart' show identityTestConnection;
import '../profile_workspace_controller_test.dart' show Host;

// Fork (Wing Voice), card t_30b4d148: the silent-turn filter is only useful if
// `lib/main.dart` wires it at `onAttention`. Drive a real WingApp (no injected
// profileControllers, which would bypass the hook) down to the native
// notification channel. Removing `silentTurnNoticeFilter(...)` in main.dart
// turns 'silent turn through WingApp posts no notification' red.
void main() {
  testWidgets('silent turn through WingApp posts no notification', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      'notification_permission_requested': true,
      'microphone_permission_requested': true,
    });
    final preferences = await SharedPreferences.getInstance();
    final appPreferences = AppPreferences(preferences);
    addTearDown(appPreferences.dispose);
    final manager = await ConnectionManager.create(preferences);
    final connection = identityTestConnection();
    await manager.importConnections(
      [connection],
      replaceExisting: true,
      canCommit: () => true,
    );
    final shown = <Map<dynamic, dynamic>>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
    const native = MethodChannel(NativeNotificationSink.channelName);
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    messenger.setMockMethodCallHandler(
      plugin,
      (call) async => switch (call.method) {
        'initialize' => true,
        'getNotificationAppLaunchDetails' => {'notificationLaunchedApp': false},
        'areNotificationsEnabled' => true,
        _ => null,
      },
    );
    messenger.setMockMethodCallHandler(native, (call) async {
      if (call.method == 'show') shown.add(call.arguments as Map);
      return call.method == 'initialize' ? [] : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(plugin, null);
      messenger.setMockMethodCallHandler(native, null);
    });
    final host = Host();
    final app = GlobalKey<WingAppState>();
    await tester.pumpWidget(
      WingApp(
        key: app,
        connManager: manager,
        appPreferences: appPreferences,
        gatewayFactory: (_, scope) => host.gateway(scope),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Host').first);
    await tester.pumpAndSettle();
    final controller = await app.currentState!.profileController(connection);
    final chat = await controller.createChat(canDispatch: () => true);
    // A reply to the chat on screen is suppressed (visible && current), so
    // leave it: the turn then completes in the background like a heartbeat.
    controller.showList();
    await tester.pumpAndSettle();

    Future<void> turn(String text) async {
      chat.composer.editText('work');
      await controller.send(chat);
      host.event('a', 'message.complete', {'text': text});
      await tester.pumpAndSettle();
    }

    // Control: a normal reply must reach the native channel exactly once, or
    // the silent assertion below would pass for the wrong reason.
    await turn('WING-SILENT-CONTROL reply');
    expect(shown, hasLength(1), reason: 'a normal reply posts one alert');
    shown.clear();

    // Heartbeat turn with empty final text: focus kind 'status', no push.
    await turn('');
    expect(shown, isEmpty, reason: 'an empty final text must not post');
  });
}
