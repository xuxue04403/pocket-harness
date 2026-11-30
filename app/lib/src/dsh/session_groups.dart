import 'host_link.dart';

/// One project's sessions: everything the Host reported for a single working
/// directory.
class SessionGroup {
  SessionGroup({required this.key, required this.sessions});

  /// The working directory, or the empty string for sessions that have none.
  final String key;
  final List<SessionSummary> sessions;

  /// Newest activity in this project, which decides where the section sits.
  DateTime get newest => sessions.isEmpty
      ? DateTime.fromMillisecondsSinceEpoch(0)
      : sessions.first.updatedAt;

  /// The folder name a person recognises. The full path would not fit on a
  /// phone and is shown verbatim below it instead.
  String get label => key.isEmpty ? '未指定目录' : basename(key);

  /// How many of this project's sessions are still working.
  int get running => sessions.where((session) => session.running).length;
}

/// Groups the flat list the Host sends into one section per working directory,
/// the way the desktop's sidebar does.
///
/// The Host answers `session/list` in activity order with no project structure
/// at all, which is why the flat list read as noise: four "未命名会话" rows in a
/// row, each with a different folder underneath. Grouping here — not on the
/// Host — keeps the wire protocol unchanged and still gives every session one
/// home.
///
/// Sections are ordered by their newest activity, except that sessions with no
/// directory always sink to the bottom: they are leftovers, and putting one at
/// the top because it was touched a minute ago pushes real projects down.
///
/// This lives outside the page so it can be tested without a widget tree, and
/// so the phone's grouping rules stay readable in one place.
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
    groups.add(SessionGroup(key: key, sessions: members));
  });
  groups.sort((a, b) {
    if (a.key.isEmpty != b.key.isEmpty) return a.key.isEmpty ? 1 : -1;
    return b.newest.compareTo(a.newest);
  });
  return groups;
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
/// placeholders that never became conversations: clicking "new session" and
/// closing the window leaves a session file whose only content is a header.
/// Those read `blank: true` and, on the machine this was written against, 8 of
/// the 14 rows in one folder were exactly that — which is why the phone showed
/// a column of "未命名会话" that the desktop did not.
///
/// The desktop's rule lives in `packages/app-core/src/lib/session-visibility.ts`
/// (`isVisibleSession`) and is the one copied here:
///
/// * an agent-spawned session (`origin: 'subagent'`) is never a row of its own;
/// * a blank session is listed only while it is the session currently open, so
///   the "new session" button still shows its placeholder while you are in it.
///
/// A second kind is dropped as well: sessions where a turn began but no person
/// ever spoke (`lastPromptAt` is null) — DSH delivers start-up context into the
/// inbox before the first user message, and those sessions are not
/// conversations. `probe/session-count.mjs` prints every count against a live
/// Host so none of this has to be taken on faith.
List<SessionSummary> sessionsWorthShowing(
  List<SessionSummary> sessions, {
  String? currentSessionId,
}) {
  return sessions.where((session) {
    if (session.spawned) return false;
    if (session.blank) return session.sessionId == currentSessionId;
    return session.used;
  }).toList();
}
