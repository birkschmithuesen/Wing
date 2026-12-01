import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../models/profile_connectors.dart';
import 'administration_repository.dart';
import 'mcp_error.dart';

enum McpToolAccessPhase { idle, reading, saving }

/// Owns one checklist for the captured profile and connector detail route.
final class McpToolAccessSession extends ChangeNotifier {
  McpToolAccessSession(this._profile, this.name, this._routeActive);

  final ProfileAdministration _profile;
  final String name;
  final bool Function() _routeActive;
  String get scopeLabel => _profile.label;

  _ConnectorPolicy? _baseline;
  List<ConnectorTool> _tools = const [];
  Set<String>? _selection;
  Set<String> _baselineSelection = const {};
  Set<String> _lastSelection = const {};
  McpToolAccessPhase _phase = McpToolAccessPhase.idle;
  String? _error;
  bool _needsReview = false;
  bool _reviewed = false;
  bool _disposed = false;
  int _notificationDepth = 0;

  McpToolAccessPhase get phase => _phase;
  String? get error => _error;
  bool get ready => _baseline != null;
  bool get readOnly => _baseline?.readOnly ?? false;
  bool get allTools => _selection == null;
  bool get reviewed => _reviewed;
  bool get canReview =>
      _phase == McpToolAccessPhase.idle && (!ready || _needsReview);
  bool get canEdit =>
      _active &&
      ready &&
      !readOnly &&
      !_needsReview &&
      _phase == McpToolAccessPhase.idle;
  bool get canSave =>
      canEdit &&
      (allTools != _baseline!.filter.all ||
          !allTools && !setEquals(_selection, _baselineSelection));
  bool get replacesPatterns =>
      _baseline?.filter.hasPatterns == true && !allTools && canSave;
  int get allowedCount => _tools.where((tool) => allowed(tool.name)).length;
  Iterable<ConnectorTool> get tools sync* {
    yield* _tools;
    if (!readOnly && _selection != null) {
      final discovered = _tools.map((tool) => tool.name).toSet();
      for (final name in _selection!.difference(discovered).toList()..sort()) {
        yield ConnectorTool(name, 'Currently unavailable from the connector');
      }
    }
  }

  bool allowed(String name) =>
      readOnly ? savedAllowed(name) : (_selection?.contains(name) ?? true);
  bool savedAllowed(String name) => _baseline?.filter.allows(name) ?? false;
  bool get savedAllTools => _baseline?.filter.all ?? false;
  bool get _active => !_disposed && _routeActive();

  void _emit() {
    if (!_active) return;
    _notificationDepth++;
    try {
      notifyListeners();
    } finally {
      _notificationDepth--;
      if (_disposed && _notificationDepth == 0) super.dispose();
    }
  }

  void chooseAll(bool all) {
    if (!canEdit || allTools == all) return;
    if (all) {
      _lastSelection = _selection!;
      _selection = null;
    } else {
      _selection = Set.of(_lastSelection);
    }
    _emit();
  }

  void chooseTool(String name, bool enabled) {
    if (!canEdit || _selection == null) return;
    if (enabled) {
      _selection!.add(name);
    } else {
      _selection!.remove(name);
    }
    _emit();
  }

  Future<void> load() async {
    if (!_active || !canReview) return;
    final alreadyOpen = ready;
    _profile.server.retain();
    _phase = McpToolAccessPhase.reading;
    _error = null;
    _emit();
    try {
      if (!_active) return;
      final current = await _read(allowReadOnly: true);
      if (!_active) return;
      final result = await _profile.server.ownedMutation(
        'POST',
        'mcp/servers/${Uri.encodeComponent(name)}/test',
        {'profile': _profile.name},
        {'profile': _profile.name},
        () => _active,
        () {},
      );
      if (!_active) return;
      final probe = ConnectorProbe.decode(
        result,
        (error) => mcpErrorMessage(error, summary: 'Could not load tools.'),
      );
      if (probe.failure case final failure?) {
        throw AdministrationFailure(failure);
      }
      _baseline = current;
      _tools = probe.tools;
      _baselineSelection = current.filter.selection(probe.tools);
      if (!alreadyOpen) {
        _selection = current.filter.all ? null : Set.of(_baselineSelection);
        _lastSelection = Set.of(_baselineSelection);
      }
      _reviewed = alreadyOpen;
      _needsReview = false;
    } on _UnavailableConnector catch (failure) {
      _error = _unavailable(failure, editing: alreadyOpen);
    } on AdministrationFailure catch (failure) {
      _error = failure.message;
    } catch (_) {
      _error = 'Could not load tool access. Try again.';
    } finally {
      _phase = McpToolAccessPhase.idle;
      _profile.server.release();
      _emit();
    }
  }

  Future<bool> save() async {
    if (!canSave) return false;
    final baseline = _baseline!;
    final selection = _selection?.toList()?..sort();
    _profile.server.retain();
    _phase = McpToolAccessPhase.saving;
    _error = null;
    _emit();
    var dispatched = false;
    var dispatchAllowed = true;
    try {
      if (!_active) return false;
      await _profile.requireProfile();
      if (!_active) return false;
      final current = await _read();
      if (!_active) return false;
      if (current.identity != baseline.identity ||
          current.revision != baseline.revision) {
        _requireReview(_changedMessage);
        return false;
      }
      // This read and write are separate stock Hermes requests. The accepted
      // preflight narrows the race but cannot make the update conditional.
      final result = await _profile.server.settingsWrite(
        _profile.name,
        {
          'mcp_servers': {
            name: {
              'tools': {'include': selection, 'exclude': <String>[]},
            },
          },
        },
        () => dispatchAllowed && _active,
        () {
          dispatched = true;
          _profile.server.connectorInventory.invalidate(_profile.name);
        },
      );
      if (result['ok'] == false) {
        throw const SettingsWriteRejected(
          'Hermes declined this tool selection.',
        );
      }
      if (result['ok'] != true || !_active) {
        throw const SettingsSaveUnconfirmed();
      }
      _profile.server.connectorInventory.invalidate(_profile.name);
      final saved = await _read(refreshInventory: true);
      if (!_active) return false;
      if (saved.identity != baseline.identity) {
        _requireReview(_changedMessage);
        return false;
      }
      if (!saved.filter.matchesSelection(selection)) {
        throw const SettingsSaveUnconfirmed();
      }
      _baseline = saved;
      _baselineSelection = saved.filter.selection(_tools);
      return true;
    } on _UnavailableConnector catch (failure) {
      _requireReview(_unavailable(failure, editing: true));
    } on SettingsWriteRejected catch (failure) {
      _error = failure.message;
    } catch (_) {
      if (dispatched) {
        _requireReview(
          'Could not confirm the save. Your selection is kept. '
          'Review the latest settings before saving again.',
        );
      } else {
        _error = 'Could not check the connector. Your selection is kept.';
      }
    } finally {
      dispatchAllowed = false;
      _phase = McpToolAccessPhase.idle;
      _profile.server.release();
      _emit();
    }
    return false;
  }

  String get _displayName => '${name[0].toUpperCase()}${name.substring(1)}';
  String get _changedMessage =>
      '$_displayName changed while you were editing. Your selection is kept. '
      'Review the latest settings before saving.';

  void _requireReview(String message) {
    _needsReview = true;
    _error = message;
  }

  String _unavailable(_UnavailableConnector reason, {required bool editing}) {
    if (reason == _UnavailableConnector.removed) {
      return editing
          ? '$_displayName was removed while you were editing. Your selection is kept.'
          : '$_displayName is no longer available in this profile.';
    }
    return editing
        ? '$_displayName can no longer be edited here. Your selection is kept.'
        : '$_displayName is managed outside this profile’s editable settings.';
  }

  Future<_ConnectorPolicy> _read({
    bool refreshInventory = false,
    bool allowReadOnly = false,
  }) async {
    final inventory = await (refreshInventory
        ? _profile.server.connectorInventory.refresh(_profile.name)
        : _profile.read('mcp/servers'));
    final connector = ProfileConnector.decodeList(
      inventory,
    ).where((row) => row.name == name).firstOrNull;
    if (connector == null) throw _UnavailableConnector.removed;
    final summary = (inventory['servers'] as List).whereType<Map>().firstWhere(
      (row) => row['name'] == name,
    );
    if (!summary.containsKey('tools')) {
      throw const FormatException('Missing MCP tool policy');
    }
    final filter = _ToolFilter.decode(summary['tools']);
    if (!connector.canConfigure) {
      if (allowReadOnly) return _ConnectorPolicy.readOnly(filter);
      throw _UnavailableConnector.managed;
    }
    final config = await _profile.read('config', {'include_defaults': 'false'});
    final servers = config['mcp_servers'];
    final entry = servers is Map ? servers[name] : null;
    if (entry is! Map<String, dynamic>) {
      if (allowReadOnly) return _ConnectorPolicy.readOnly(filter);
      throw _UnavailableConnector.managed;
    }
    final rawTools = entry['tools'];
    final identity = {...entry}..remove('tools');
    if (rawTools is Map<String, dynamic>) {
      identity['tools'] = {...rawTools}
        ..remove('include')
        ..remove('exclude');
      if ((identity['tools'] as Map).isEmpty) identity.remove('tools');
    }
    return _ConnectorPolicy(
      _fingerprint(identity),
      _fingerprint([rawTools, summary['tools']]),
      filter,
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_notificationDepth == 0) super.dispose();
  }
}

enum _UnavailableConnector { removed, managed }

final class _ConnectorPolicy {
  const _ConnectorPolicy(this.identity, this.revision, this.filter);
  const _ConnectorPolicy.readOnly(this.filter)
    : identity = null,
      revision = null;
  final Digest? identity, revision;
  final _ToolFilter filter;
  bool get readOnly => identity == null;
}

Digest _fingerprint(Object? value) =>
    sha256.convert(utf8.encode(jsonEncode(_canonicalJson(value))));

Object? _canonicalJson(Object? value) => switch (value) {
  Map<String, dynamic>() => {
    for (final key in value.keys.toList()..sort())
      key: _canonicalJson(value[key]),
  },
  List() => value.map(_canonicalJson).toList(),
  _ => value,
};

final class _ToolFilter {
  _ToolFilter(this.include, this.exclude)
    : _exact = (include ?? exclude).toSet(),
      _patterns = [
        for (final pattern in include ?? exclude)
          if (_isPattern(pattern)) _compilePattern(pattern),
      ];

  factory _ToolFilter.decode(Object? wire) {
    if (wire == null) return _ToolFilter(null, const []);
    if (wire is! Map) throw const FormatException('Invalid MCP tool policy');
    return _ToolFilter(_names(wire['include']), _names(wire['exclude']) ?? []);
  }

  final List<String>? include;
  final List<String> exclude;
  final Set<String> _exact;
  final List<RegExp> _patterns;
  bool get all => include == null && exclude.isEmpty;
  bool get hasPatterns => exclude.isNotEmpty || _patterns.isNotEmpty;

  bool allows(String name) {
    final matches =
        _exact.contains(name) ||
        _patterns.any((pattern) => pattern.hasMatch(name));
    return include != null ? matches : !matches;
  }

  Set<String> selection(Iterable<ConnectorTool> tools) => {
    for (final tool in tools)
      if (allows(tool.name)) tool.name,
    for (final name in include ?? const <String>[])
      if (!_isPattern(name)) name,
  };

  bool matchesSelection(List<String>? selection) => selection == null
      ? all
      : include != null &&
            exclude.isEmpty &&
            setEquals(include!.toSet(), selection.toSet());

  static List<String>? _names(Object? wire) => switch (wire) {
    null => null,
    String() => [wire],
    List() when wire.every((item) => item is String) => wire.cast<String>(),
    _ => throw const FormatException('Invalid MCP tool filter'),
  };
}

bool _isPattern(String name) =>
    name.contains('*') || name.contains('?') || name.contains('[');

RegExp _compilePattern(String pattern) {
  final regex = StringBuffer('^');
  for (var index = 0; index < pattern.length; index++) {
    final char = pattern[index];
    if (char == '*') {
      regex.write('.*');
    } else if (char == '?') {
      regex.write('.');
    } else if (char == '[') {
      // A leading ] inside a class is a member, as in Python fnmatch.
      var start = index + 1;
      final negated = start < pattern.length && pattern[start] == '!';
      if (negated) start++;
      final end = pattern.indexOf(
        ']',
        start < pattern.length && pattern[start] == ']' ? start + 1 : start,
      );
      if (end < 0) {
        regex.write(r'\[');
        continue;
      }
      final members = pattern.substring(start, end);
      regex.write(_characterClass(members, negated));
      index = end;
    } else {
      regex.write(RegExp.escape(char));
    }
  }
  return RegExp('$regex\$', dotAll: true, unicode: true);
}

String _characterClass(String members, bool negated) {
  final points = members.runes.toList();
  final characterClass = StringBuffer();
  String escape(int code) => '\\u{${code.toRadixString(16)}}';
  for (var index = 0; index < points.length; index++) {
    if (index + 2 < points.length && points[index + 1] == 45) {
      if (points[index] <= points[index + 2]) {
        characterClass.write(
          '${escape(points[index])}-${escape(points[index + 2])}',
        );
      }
      index += 2;
    } else {
      characterClass.write(escape(points[index]));
    }
  }
  if (characterClass.isEmpty) return negated ? '.' : '(?!)';
  return '[${negated ? '^' : ''}$characterClass]';
}
