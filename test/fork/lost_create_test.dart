import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wing/core/models/browser_actions.dart';
import 'package:wing/core/models/chat_list_view.dart';
import 'package:wing/core/services/app_preferences.dart';
import 'package:wing/core/services/chat_browser_data.dart';
import 'package:wing/core/services/connection_access.dart';
import 'package:wing/core/services/connection_manager.dart';
import 'package:wing/core/services/profile_workspace_controller.dart';

import '../support/browser_mutations_fixture.dart';

// Card t_9104e6af: `session.create` succeeds on the server but its reply is
// lost (socket closed). Named mutants:
//  - M1 "project wording": the New chat catch keeps mapping every failure to
//    "The project change was not acknowledged" (drop LostCreate.newChatError).
//  - M2 "no adoption": LostCreate.create never adopts the orphan and always
//    creates again (drop the _adopt branch) -> second chat on retry.
void main() {
  late BrowserMutationsFixture host;
  late ProfileWorkspaceController controller;
  late AppPreferences appPreferences;
  late ChatBrowserData browser;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    host = BrowserMutationsFixture();
    final preferences = await SharedPreferences.getInstance();
    appPreferences = AppPreferences(preferences);
    controller = ProfileWorkspaceController(
      access: ConnectionAccess(
        connection: SavedConnection(
          id: 'host',
          label: 'Test server',
          host: 'localhost',
          port: 1,
          apiKey: '',
        ),
        dashboardOAuth: null,
      ),
      connectionIdentity: 'lost-create',
      preferences: preferences,
      appPreferences: appPreferences,
      gatewayFactory: host.gateway,
    );
    await controller.initialize();
    browser = ChatBrowserData(controller);
  });
  tearDown(() {
    browser.dispose();
    controller.dispose();
    appPreferences.dispose();
  });

  Future<BrowserActionSession> projectActions() async {
    final session = await browser.projectActionsFor(
      controller.current!.scope,
      BrowserProject.fromWire(
        controller.current!.projects.firstWhere((p) => p['id'] == 'p2'),
      ),
    );
    return session!;
  }

  test('lost create reply: no project wording, retry adopts the one chat', () async {
    host.loseCreateReplies = 1;
    final session = await projectActions();
    addTearDown(session.dispose);

    expect(await session.perform(BrowserAction.newChat), isFalse);
    final error = session.state.error!;
    expect(error, isNot(contains('project change')));
    expect(error, contains('Connection lost while creating the chat'));
    expect(host.serverCreated, hasLength(1), reason: 'server made the chat');

    // Reconnected: the same action again must open the chat the server made.
    expect(await session.perform(BrowserAction.newChat), isTrue);
    expect(controller.current!.chat!.key.sessionId, 'lost-chat-0');
    expect(
      host.wireCalls.where((method) => method == 'session.create'),
      hasLength(1),
      reason: 'the retry must not create a second chat',
    );
    expect(host.serverCreated, hasLength(1));
  });

  test('a failed create that left no chat is created normally on retry', () async {
    final session = await projectActions();
    addTearDown(session.dispose);
    host.loseCreateReplies = 0;
    expect(await session.perform(BrowserAction.newChat), isTrue);
    expect(controller.current!.chat!.key.sessionId, 'new-chat');
  });
}
