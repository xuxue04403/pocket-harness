import 'host_link.dart';

/// One project's sessions: either a workspace the Host files sessions under, or
/// — on a Host that has no workspaces — a single working directory.
class SessionGroup {
  SessionGroup({
    required this.key,
    required this.sessions,
    this.title = '',
    this.path = '',
  });

  /// The workspace id, or the working directory when there is no workspace.
  final String key;
  final List<SessionSummary> sessions;

  /// What the person called this project on the computer, if anything.
  final String title;

  /// The folder this project lives in.
  final String path;

  /// Newest activity in this project, which decides where the section sits.
  DateTime get newest => sessions.isEmpty
      ? DateTime.fromMillisecondsSinceEpoch(0)
      : sessions.first.updatedAt;

  /// The name a person recognises. A workspace title wins because that is what
  /// the desktop shows; otherwise the folder name, which is what the desktop
  /// falls back to as well (`ws.title || ws.path || ws.workspaceId`).
  String get label {
    if (title.isNotEmpty) return title;
    if (path.isEmpty) return '未指定目录';
    return basename(path);
  }

  /// The dim suffix on the header: the full folder, when the label is a title.
  String get detail => title.isEmpty || path.isEmpty ? '' : path;

  /// How many of this project's sessions are still working.
  int get running => sessions.where((session) => session.running).length;
}

/// Groups the flat list the Host sends into the sections the desktop sidebar
/// draws: one per workspace, in activity order.
///
/// This is the fix for a tree that did not match the computer. The Host answers
/// `session/list` with every record it ever made — 1063 rows on the machine this
/// was written against — and the phone used to bucket all of them by directory.
/// The desktop draws none of that: it draws `workspace.sessionIds` and nothing
/// else, so 551 rows that belong to no workspace sat in the phone's tree and
/// nowhere on the computer. Those rows are the "未命名会话" the phone showed.
///
/// Sections are ordered by their newest session rather than by the order the
/// Host lists workspaces in (creation order): a phone opening on eighteen idle
/// projects to reach the one being used right now is not the index anybody
/// wants. Workspaces with nothing visible are dropped, so the list is only what
/// it can actually open.
///
/// Lives outside the page so it can be tested without a widget tree.
List<SessionGroup> groupSessionsByWorkspace(
  List<SessionSummary> sessions,
  WorkspaceCatalog catalog,
) {
  if (catalog.workspaces.isEmpty) return groupSessionsByProject(sessions);
  // A workspace can list the same id twice; a session can only be drawn once.
  final drawn = sessions.where((session) => catalog.assigned.contains(session.sessionId)).toSet();
  final byId = {for (final session in sessions) session.sessionId: session};
  final groups = <SessionGroup>[];
  for (final workspace in catalog.workspaces) {
    final members = <SessionSummary>[];
    final seen = <String>{};
    for (final id in workspace.sessionIds) {
      if (!seen.add(id)) continue;
      final session = byId[id];
      if (session == null || !drawn.contains(session)) continue;
      members.add(session);
    }
    if (members.isEmpty) continue;
    members.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    groups.add(
      SessionGroup(
        key: workspace.workspaceId,
        title: workspace.title,
        path: workspace.path,
        sessions: members,
      ),
    );
  }
  groups.sort((a, b) => b.newest.compareTo(a.newest));
  return groups;
}

/// Groups the flat list the Host sends into one section per working directory.
///
/// Only used when the Host has no workspaces to offer — an older plugin, or a
/// Host whose `workspace/follow` did not answer. Then the directory is the only
/// structure there is, and it is better than one flat list.
///
/// Sections are ordered by their newest activity, except that sessions with no
/// directory always sink to the bottom: they are leftovers, and putting one at
/// the top because it was touched a minute ago pushes real projects down.
List<SessionGroup> groupSessionsByProject(List<SessionSummary> sessions) {
  final buckets = <String, List<SessionSummary>>{};
  for (final session in sessions) {
    final cwd = session.cwd;
    final key = cwd == null || cwd.isEmpty ? '' : cwd;
    (buckets[key] ??= <SessionSummary>[]).add(session);
  }
  final groups = <SessionGroup>[];
  buckets.forEach((key, members) {
    // The Host already sorts by activity, but a group is only as recent as its
    // newest member, and that is what decides where the section sits.
    members.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    groups.add(SessionGroup(key: key, path: key, sessions: members));
  });
  groups.sort((a, b) {
    if (a.key.isEmpty != b.key.isEmpty) return a.key.isEmpty ? 1 : -1;
    return b.newest.compareTo(a.newest);
  });
  return groups;
}

/// The tree the page draws: workspaces when the Host has them, directories when
/// it does not.
List<SessionGroup> sessionTree(List<SessionSummary> sessions, WorkspaceCatalog catalog) {
  return catalog.workspaces.isEmpty
      ? groupSessionsByProject(sessions)
      : groupSessionsByWorkspace(sessions, catalog);
}

/// The last path segment, for a chat title that fits on one line.
String basename(String path) {
  var trimmed = path;
  while (trimmed.length > 1 &&
      (trimmed.endsWith(r'\') || trimmed.endsWith('/'))) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  final cut = trimmed.lastIndexOf(RegExp(r'[\\/]'));
  final name = cut == -1 ? trimmed : trimmed.substring(cut + 1);
  return name.isEmpty ? trimmed : name;
}

/// The projects a freshly opened page folds shut, keyed the way the page keys
/// them.
///
/// The page opens as a project index rather than a session list: 22 projects of
/// 900-odd sessions all expanded is the same wall of titles the grouping exists
/// to remove, only indented and slower to scroll. Everything starts folded so
/// the first screen answers "which projects do I have", and opening one answers
/// "what is in it". Kept here rather than in the widget so the rule is testable
/// without a widget tree.
Set<String> projectsFoldedOnOpen(List<SessionGroup> groups) {
  return groups.map((group) => group.key).toSet();
}

/// The sessions worth a row on the phone.
///
/// DSH answers `session/list` with every session it ever created, including
/// placeholders that never became conversations and — the case that made the
/// tree unrecognisable — hundreds of records that belong to no project at all.
/// The desktop's rule is `sessionVisible` in
/// `ref/ds-harness-remote/packages/app-core/src/lib/session-visibility.ts` plus
/// the drawer's workspace partition in
/// `packages/app-core/src/screens/host-sessions-drawer.tsx`:
///
/// * an agent-spawned session (`origin: 'subagent'`) is never a row of its own;
/// * a blank session is listed only while it is the session currently open, so
///   the "new session" button still shows its placeholder while you are in it;
/// * an archived session is hidden (`filterMode: 'hideArchived'`);
/// * a session belongs in the sidebar only if some workspace holds it. The
///   desktop never draws the ones that do not, and neither does this any more.
///
/// With a [catalog] that lists no workspaces — an older Host, or one that did
/// not answer `workspace/follow` — there is no membership to test, so the
/// previous rule stands: keep what somebody has actually sent a message to.
/// That rule is the one that dropped the ghost shells; it is not good enough on
/// its own, because it cannot tell a real session apart from a record the Host
/// started on its own, but it is better than an empty list.
List<SessionSummary> sessionsWorthShowing(
  List<SessionSummary> sessions, {
  String? currentSessionId,
  WorkspaceCatalog catalog = WorkspaceCatalog.empty,
}) {
  final byWorkspace = catalog.workspaces.isNotEmpty;
  final assigned = catalog.assigned;
  return sessions.where((session) {
    if (session.spawned) return false;
    if (session.blank) return session.sessionId == currentSessionId;
    if (catalog.archived.contains(session.sessionId)) return false;
    if (!byWorkspace) return session.used;
    return assigned.contains(session.sessionId);
  }).toList();
}
