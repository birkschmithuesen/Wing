import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wing/core/models/browser_actions.dart';
import 'package:wing/core/models/chat_list_view.dart';
import 'package:wing/core/services/app_preferences.dart';
import 'package:wing/core/services/chat_browser_data.dart';
import 'package:wing/core/services/connection_access.dart';
import 'package:wing/core/services/connection_manager.dart';
import 'package:wing/core/services/profile_workspace_controller.dart';
import 'package:wing/fork/lost_create.dart';

import '../support/browser_mutations_fixture.dart';

// Card t_9104e6af: `session.create` succeeds on the server but its reply is
// lost (socket closed). Named mutants:
//  - M1 "project wording": the New chat catch keeps mapping every failure to
//    "The project change was not acknowledged" (drop LostCreate.newChatError).
//  - M4 "no adoption": LostCreate.create never adopts the orphan and always
//    creates again (drop the _adopt branch) -> second chat on retry.
//  - M2 "any directory": LostCreate._sameDirectory ends with `return true;`
//    instead of comparing the trimmed paths.
//  - M7 "no age bound": drop the `fresh` check so a lost request is adopted
//    however old it is.
//  - M5 "any age": `started >= since &&` replaced by `true &&` in _adopt.
//  - M6 "any source": `row['source'] == source &&` replaced by `true &&`.
//  - M8 "pending kept after adopt": `_pending[gateway]?.remove(key);` deleted
//    from LostCreate.create -> the next New chat adopts the same chat again.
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
    LostCreate.now = DateTime.now;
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

  // A decoy is an empty chat the server lists BEFORE the real orphan
  // (newer last_active), so only the adoption filters can reject it.
  Map<String, dynamic> decoy({
    String cwd = '/Mobile app',
    String source = 'gui',
    double startedAgo = 0,
  }) {
    final nowSeconds = DateTime.now().millisecondsSinceEpoch / 1000;
    return {
      'id': 'decoy',
      'title': 'New chat',
      'source': source,
      'cwd': cwd,
      'started_at': nowSeconds - startedAgo,
      'last_active': nowSeconds + 600,
      'message_count': 0,
    };
  }

  Future<void> expectOrphanAdopted(BrowserActionSession session) async {
    host.loseCreateReplies = 1;
    expect(await session.perform(BrowserAction.newChat), isFalse);
    expect(host.serverCreated, hasLength(1));
    expect(await session.perform(BrowserAction.newChat), isTrue);
    expect(controller.current!.chat!.key.sessionId, 'lost-chat-0');
    expect(
      host.wireCalls.where((method) => method == 'session.create'),
      hasLength(1),
      reason: 'the retry must adopt, not create again',
    );
  }

  test('adoption skips an empty chat in a different directory', () async {
    host.serverDecoys.add(decoy(cwd: '/elsewhere'));
    final session = await projectActions();
    addTearDown(session.dispose);
    await expectOrphanAdopted(session);
  });

  test('adoption skips an empty chat from another source', () async {
    host.serverDecoys.add(decoy(source: 'cli'));
    final session = await projectActions();
    addTearDown(session.dispose);
    await expectOrphanAdopted(session);
  });

  test('adoption skips an empty chat started long before the request', () async {
    host.serverDecoys.add(decoy(startedAgo: 300));
    final session = await projectActions();
    addTearDown(session.dispose);
    await expectOrphanAdopted(session);
  });

  test('adoption matches a directory that differs by a trailing slash', () async {
    final session = await projectActions();
    addTearDown(session.dispose);
    host.loseCreateReplies = 1;
    expect(await session.perform(BrowserAction.newChat), isFalse);
    host.serverCreated.single['cwd'] = '/Mobile app/';
    expect(await session.perform(BrowserAction.newChat), isTrue);
    expect(controller.current!.chat!.key.sessionId, 'lost-chat-0');
    expect(
      host.wireCalls.where((method) => method == 'session.create'),
      hasLength(1),
    );
  });

  test('a failed create that left no chat is created normally on retry', () async {
    host.loseCreateReplies = 1;
    host.loseCreateReplyKeepsNoRow = true;
    final session = await projectActions();
    addTearDown(session.dispose);

    expect(await session.perform(BrowserAction.newChat), isFalse);
    expect(host.serverCreated, isEmpty, reason: 'server kept no chat');

    expect(await session.perform(BrowserAction.newChat), isTrue);
    expect(controller.current!.chat!.key.sessionId, 'new-chat');
    expect(
      host.wireCalls.where((method) => method == 'session.create'),
      hasLength(2),
      reason: 'the failed call plus exactly one normal create',
    );
  });

  Future<void> retryAfter(Duration wait, {required bool adopts}) async {
    final session = await projectActions();
    addTearDown(session.dispose);
    host.loseCreateReplies = 1;
    expect(await session.perform(BrowserAction.newChat), isFalse);
    final later = DateTime.now().add(wait);
    LostCreate.now = () => later;
    expect(await session.perform(BrowserAction.newChat), isTrue);
    expect(
      controller.current!.chat!.key.sessionId,
      adopts ? 'lost-chat-0' : 'new-chat',
    );
    expect(
      host.wireCalls.where((method) => method == 'session.create'),
      hasLength(adopts ? 1 : 2),
    );
  }

  test('a retry within five minutes still adopts the orphan', () async {
    await retryAfter(const Duration(minutes: 4), adopts: true);
  });

  test('a retry after more than five minutes creates a new chat', () async {
    await retryAfter(const Duration(minutes: 6), adopts: false);
  });

  test('a new chat after an adopted retry is a new chat', () async {
    final session = await projectActions();
    addTearDown(session.dispose);
    await expectOrphanAdopted(session);
    expect(await session.perform(BrowserAction.newChat), isTrue);
    expect(controller.current!.chat!.key.sessionId, 'new-chat');
  });
}
