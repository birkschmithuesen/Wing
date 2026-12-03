import '../core/models/session_visibility.dart';
import '../core/services/connection_manager.dart'
    show DashboardRequestNotSentException;
import '../core/services/profile_gateway.dart';
import '../core/services/workspace_connection_failure.dart';

/// A `session.create` whose reply was lost (socket closed, request timeout)
/// may still have succeeded on the server. Upstream reports that as a plain
/// failure and the next tap creates a second chat, orphaning the first.
///
/// The fork remembers the lost request per gateway and working directory.
/// The next create for the same directory first looks for the chat the lost
/// request produced (same source, same directory, started after the request,
/// still empty) and resumes it instead of creating another one.
abstract final class LostCreate {
  static const failureMessage =
      'Connection lost while creating the chat. It may already exist, so tap '
      'New chat again once the connection is back.';

  /// Clock skew between phone and server that adoption tolerates.
  static const _skew = Duration(seconds: 120);

  /// A lost request older than this is forgotten, not adopted: the empty chat
  /// it may have left is then too likely to be one the user made on purpose.
  static const maxPendingAge = Duration(minutes: 5);

  /// Clock used for the pending bound; tests replace it.
  static DateTime Function() now = DateTime.now;

  static final Expando<Map<String, DateTime>> _pending =
      Expando<Map<String, DateTime>>('lostCreate');

  static const genericMessage =
      'Could not create the chat. Check the connection and try again.';

  /// User-facing text for a failed New chat. A transport loss after the
  /// request was sent is the lost-reply case; a request that was never sent
  /// and unclassified failures get a neutral text. Intentional StateError and
  /// FormatException messages (profile changed, project unavailable, ...)
  /// keep their own wording.
  static String newChatError(Object error, String message) {
    if (error is! DashboardRequestNotSentException &&
        isTemporaryWorkspaceFailure(error)) {
      return failureMessage;
    }
    return message.isNotEmpty ? message : genericMessage;
  }

  /// `ProfileGateway.createSession` with adoption of a previously lost create.
  static Future<Map<String, dynamic>> create(
    ProfileGateway gateway, {
    required bool cwdExplicit,
    required bool Function() canDispatch,
    String? cwd,
  }) async {
    final key = cwd ?? '';
    final lost = _pending[gateway]?[key];
    if (lost != null) {
      final fresh = now().difference(lost) <= maxPendingAge;
      final adopted = fresh ? await _adopt(gateway, lost, cwd) : null;
      _pending[gateway]?.remove(key);
      if (adopted != null) return adopted;
    }
    final requested = now();
    try {
      return await gateway.createSession(
        cwd: cwd,
        cwdExplicit: cwdExplicit,
        canDispatch: canDispatch,
      );
    } catch (error) {
      if (isTemporaryWorkspaceFailure(error)) {
        (_pending[gateway] ??= {})[key] = requested;
      }
      rethrow;
    }
  }

  static Future<Map<String, dynamic>?> _adopt(
    ProfileGateway gateway,
    DateTime requested,
    String? cwd,
  ) async {
    final source = gateway.sourceFor(guiSessionSource);
    final since =
        requested.subtract(_skew).millisecondsSinceEpoch / 1000.0;
    try {
      final page = await gateway.sessions(
        visibility: SessionVisibility.all,
        limit: 20,
      );
      final match = page.rows.where((row) {
        final started = row['started_at'];
        return row['source'] == source &&
            row['message_count'] == 0 &&
            started is num &&
            started >= since &&
            _sameDirectory(row['cwd'], cwd);
      }).firstOrNull;
      if (match == null) return null;
      return await gateway.resume(match['id'] as String, cwd: cwd);
    } catch (_) {
      // Adoption is best effort; a failed lookup falls back to a fresh create.
      return null;
    }
  }

  static bool _sameDirectory(Object? rowCwd, String? cwd) {
    if (cwd == null) return true;
    if (rowCwd is! String) return false;
    String trim(String path) => path.length > 1 && path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    return trim(rowCwd) == trim(cwd);
  }
}
