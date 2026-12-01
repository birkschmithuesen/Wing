import 'package:flutter/material.dart';

import '../../models/profile_connectors.dart';
import '../../services/mcp_tool_access_session.dart';
import '../../theme/wing_theme.dart';
import '../../widgets/selection_viewport.dart';
import '../../widgets/studio_error.dart';
import '../../widgets/studio_form_actions.dart';
import '../../widgets/studio_loading.dart';
import '../../widgets/studio_selection_tile.dart';
import 'admin_widgets.dart';

class AdminMcpToolAccessPage extends StatefulWidget {
  const AdminMcpToolAccessPage({super.key, required this.createSession});

  final McpToolAccessSession Function() createSession;

  @override
  State<AdminMcpToolAccessPage> createState() => _AdminMcpToolAccessPageState();
}

class _AdminMcpToolAccessPageState extends State<AdminMcpToolAccessPage> {
  late final _session = widget.createSession();
  final _scroll = ScrollController();
  String _search = '';
  bool _allowedOnly = false;

  @override
  void initState() {
    super.initState();
    _session.load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _session.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final saved = await _session.save();
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop(true);
    } else if (_session.error != null && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  Widget _recovery(String error) => Semantics(
    liveRegion: true,
    child: StudioError(
      error,
      stacked: MediaQuery.textScalerOf(context).scale(14) > 21,
      action: _session.canReview
          ? StudioButtonPress(
              child: IconButton(
                tooltip: _session.ready ? 'Review latest settings' : 'Retry',
                onPressed: _session.load,
                icon: const Icon(Icons.refresh),
              ),
            )
          : null,
    ),
  );

  Widget _modes() => AdminGroup(
    children: [
      RadioGroup<bool>(
        groupValue: _session.allTools,
        onChanged: (value) {
          if (value != null) _session.chooseAll(value);
        },
        child: Column(
          children: [
            StudioRadioTile<bool>(
              value: true,
              enabled: _session.canEdit,
              title: const Text('All tools'),
              subtitle: const Text(
                'Allow new tools when the connector adds them.',
              ),
            ),
            const Divider(height: 1),
            StudioRadioTile<bool>(
              value: false,
              enabled: _session.canEdit,
              title: const Text('Selected tools'),
              subtitle: const Text('Only allow the tools you select.'),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _searchTools() => Row(
    children: [
      Expanded(
        child: viewportSelection(
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search tools',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) => setState(() => _search = value),
          ),
        ),
      ),
      const SizedBox(width: WingSpacing.sm),
      StudioButtonPress(
        child: IconButton(
          tooltip: 'Show allowed tools only',
          isSelected: _allowedOnly,
          icon: const Icon(Icons.filter_list),
          onPressed: () => setState(() => _allowedOnly = !_allowedOnly),
        ),
      ),
    ],
  );

  Widget _toolTile(ConnectorTool tool) {
    final allowed = _session.allowed(tool.name);
    final detail = [
      if (tool.description.isNotEmpty) tool.description,
      if (_session.reviewed && allowed != _session.savedAllowed(tool.name))
        _session.savedAllowed(tool.name)
            ? 'Allowed in the saved settings'
            : 'Excluded in the saved settings',
    ];
    return Column(
      key: ValueKey(tool.name),
      children: [
        StudioSelectionTile(
          value: allowed,
          title: Text(tool.name),
          subtitle: detail.isEmpty ? null : Text(detail.join('\n')),
          onChanged: _session.canEdit && !_session.allTools
              ? (value) => _session.chooseTool(tool.name, value)
              : null,
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _checklist() {
    final query = _search.trim().toLowerCase();
    final tools = _session.tools.where((tool) {
      return (!_allowedOnly || _session.allowed(tool.name)) &&
          (query.isEmpty ||
              tool.name.toLowerCase().contains(query) ||
              tool.description.toLowerCase().contains(query));
    }).toList();
    final theme = Theme.of(context);
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          sliver: SliverList.list(
            children: [
              if (_session.error case final error?) _recovery(error),
              Text(_session.name, style: theme.textTheme.titleMedium),
              if (_session.ready) ...[
                const SizedBox(height: WingSpacing.md),
                if (_session.readOnly)
                  const AdminNotice('Tool access is managed on Hermes.')
                else ...[
                  if (_session.reviewed)
                    AdminNotice(
                      _session.savedAllTools
                          ? 'Latest settings allow all tools. Review your selection below.'
                          : 'Latest settings loaded. Review your selection below.',
                    ),
                  _modes(),
                ],
                if (_session.replacesPatterns)
                  const AdminNotice(
                    'Saving Selected tools replaces the existing filter with this list.',
                  ),
                const SizedBox(height: WingSpacing.md),
                _searchTools(),
                const SizedBox(height: WingSpacing.sm),
                Text(
                  '${tools.length} ${tools.length == 1 ? 'tool' : 'tools'} shown',
                  style: theme.textTheme.bodySmall,
                ),
                if (tools.isEmpty)
                  AdminNotice(
                    query.isNotEmpty || _allowedOnly
                        ? 'No tools match this view.'
                        : 'The connector returned no tools.',
                  ),
              ],
            ],
          ),
        ),
        if (_session.ready)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            sliver: SliverList.builder(
              itemCount: tools.length,
              itemBuilder: (_, index) => _toolTile(tools[index]),
            ),
          ),
      ],
    );
  }

  Widget _footer(BuildContext context, bool saving) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _session.allTools
                  ? 'All tools allowed'
                  : '${_session.allowedCount} allowed',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: WingSpacing.sm),
          StudioFormActions(
            onCancel: () => Navigator.of(context).pop(),
            onConfirm: _session.canSave ? _save : null,
            confirmLabel: 'Save tool access',
            progressLabel: 'Saving tool access',
            busy: saving,
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final saving = _session.phase == McpToolAccessPhase.saving;
      return PopScope(
        canPop: !saving,
        child: AdminPage(
          title: 'Tool access',
          scope: _session.scopeLabel,
          bottomNavigationBar: _session.ready && !_session.readOnly
              ? _footer(context, saving)
              : null,
          child: StudioPageLoading(
            active: _session.phase == McpToolAccessPhase.reading,
            label: 'Loading MCP tools',
            child: _checklist(),
          ),
        ),
      );
    },
  );
}
