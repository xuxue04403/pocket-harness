import 'package:material_ui/material_ui.dart';

import '../dsh/host_link.dart';
import '../dsh/session_groups.dart';

/// What the person chose before a session exists.
class NewSessionChoice {
  const NewSessionChoice({this.agentPreset, this.cwd, this.workspaceId, this.workspaceLabel});

  /// Preset id, or null to let the Host use its default.
  final String? agentPreset;

  /// Working directory, or null to let the Host pick its default.
  final String? cwd;

  /// The project this session is filed under, or null for a Host without
  /// workspaces. This is what makes the new session appear in the desktop
  /// sidebar; a session created with only a directory never does.
  final String? workspaceId;

  /// The folder behind [workspaceId], for the chat title until a real one exists.
  final String? workspaceLabel;
}

/// Asks for the things `session/create` can be told: a preset, and where the
/// session belongs.
///
/// A Host with workspaces is asked which project — that is the same question the
/// desktop asks, and answering it with a raw path is what used to make sessions
/// that existed on the phone and nowhere on the computer. An older Host without
/// workspaces still gets the directory field.
///
/// The sheet does not create the session itself; the caller does, so a failure
/// can be reported on the page that owns the connection.
Future<NewSessionChoice?> showNewSessionSheet(
  BuildContext context, {
  required Future<List<AgentPreset>> Function() presets,
  List<Workspace> workspaces = const [],
  String? initialCwd,
  String? initialWorkspaceId,
}) {
  return showModalBottomSheet<NewSessionChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _NewSessionSheet(
      presets: presets,
      workspaces: workspaces,
      initialCwd: initialCwd,
      initialWorkspaceId: initialWorkspaceId,
    ),
  );
}

class _NewSessionSheet extends StatefulWidget {
  const _NewSessionSheet({
    required this.presets,
    this.workspaces = const [],
    this.initialCwd,
    this.initialWorkspaceId,
  });

  /// A factory rather than a future: retrying has to issue a new request, and
  /// re-listening to the future that already failed just replays the error.
  final Future<List<AgentPreset>> Function() presets;
  final List<Workspace> workspaces;
  final String? initialCwd;
  final String? initialWorkspaceId;

  @override
  State<_NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends State<_NewSessionSheet> {
  late Future<List<AgentPreset>> _presets = widget.presets();
  late final TextEditingController _cwd = TextEditingController(text: widget.initialCwd ?? '');

  /// Null means "whatever the Host defaults to". The roster marks one preset as
  /// default, and picking it explicitly would pin this session to it even if the
  /// Host's default changes later, so the default is offered as its own option.
  String? _preset;

  /// The chosen project. Defaults to the one used last, because people work in
  /// the same project for a stretch.
  late String? _workspaceId = widget.initialWorkspaceId ?? _onlyWorkspace;

  String? get _onlyWorkspace => widget.workspaces.length == 1 ? widget.workspaces.single.workspaceId : null;

  Workspace? get _workspace {
    for (final workspace in widget.workspaces) {
      if (workspace.workspaceId == _workspaceId) return workspace;
    }
    return null;
  }

  @override
  void dispose() {
    _cwd.dispose();
    super.dispose();
  }

  void _submit() {
    final cwd = _cwd.text.trim();
    final workspace = _workspace;
    Navigator.of(context).pop(
      NewSessionChoice(
        agentPreset: _preset,
        // The Host treats the two as alternatives; sending both would pin the
        // session to a directory that may not be the workspace's own.
        workspaceId: workspace?.workspaceId,
        workspaceLabel: workspace?.path,
        cwd: workspace != null ? null : (cwd.isEmpty ? null : cwd),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasWorkspaces = widget.workspaces.isNotEmpty;
    return SafeArea(
      child: Padding(
        // Keeps the fields above the keyboard while it is open.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              Text('新建会话', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                hasWorkspaces
                    ? '会话跑在电脑上，这里只决定它属于哪个项目、用哪套工具。'
                    : '会话跑在电脑上，这里只决定它用哪套工具和工作目录。',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              Text('智能体预设', style: theme.textTheme.labelLarge),
              FutureBuilder<List<AgentPreset>>(
                future: _presets,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '读不到预设清单：${snapshot.error}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _presets = widget.presets()),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    );
                  }
                  final roster = snapshot.data ?? const <AgentPreset>[];
                  final defaultPreset = roster.where((p) => p.isDefault).firstOrNull;
                  return Column(
                    children: [
                      _PresetTile(
                        label: defaultPreset == null ? '电脑的默认预设' : '电脑的默认预设（${defaultPreset.label}）',
                        description: '跟随电脑上的设置，之后改默认值也会影响新的会话。',
                        selected: _preset == null,
                        onTap: () => setState(() => _preset = null),
                      ),
                      for (final preset in roster)
                        _PresetTile(
                          label: preset.label,
                          description: preset.description,
                          selected: _preset == preset.id,
                          onTap: () => setState(() => _preset = preset.id),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              if (hasWorkspaces) ...[
                Text('工作区', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(
                  '和电脑侧栏里的分组一致。选「不指定」会新建一个不属于任何项目的会话，电脑上看不到它。',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                _PresetTile(
                  label: '不指定工作区',
                  description: '只按目录创建，电脑侧栏不会列出它。',
                  selected: _workspaceId == null,
                  onTap: () => setState(() => _workspaceId = null),
                ),
                for (final workspace in widget.workspaces)
                  _PresetTile(
                    label: workspace.title.isNotEmpty ? workspace.title : basename(workspace.path),
                    description: workspace.path.isEmpty ? null : workspace.path,
                    selected: _workspaceId == workspace.workspaceId,
                    onTap: () => setState(() => _workspaceId = workspace.workspaceId),
                  ),
                // A directory typed by hand is still allowed when no workspace is
                // chosen, so "somewhere outside the projects" stays possible.
                if (_workspaceId == null) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _cwd,
                    style: theme.textTheme.bodySmall,
                    decoration: const InputDecoration(
                      hintText: '留空则用电脑的默认目录，例如 D:\\work\\project',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ] else ...[
                Text('工作目录', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                TextField(
                  controller: _cwd,
                  style: theme.textTheme.bodySmall,
                  decoration: const InputDecoration(
                    hintText: '留空则用电脑的默认目录，例如 D:\\work\\project',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(onPressed: _submit, child: const Text('创建会话')),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.label,
    required this.selected,
    required this.onTap,
    this.description,
  });

  final String label;
  final String? description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
      ),
      title: Text(label),
      subtitle: description == null
          ? null
          : Text(description!, maxLines: 3, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    );
  }
}
