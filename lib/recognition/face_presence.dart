/// Which tracker ids were seen recently enough to still count as present.
///
/// The tracker already remembers a box for a few missed frames, and a single
/// missed detection should not restart an attempt. That tolerance is measured
/// in frames, so it silently changes with the frame rate; this registry puts a
/// wall-clock bound on it. An id that has not been seen for longer than [grace]
/// is dropped, and the caller discards that id's recognition state.
///
/// The registry stores no identity of its own. It only answers "is this id
/// still around"; a brand-new face always arrives with a brand-new tracker id,
/// so presence can never be the thing that hands one person's name to another.
class FacePresence {
  FacePresence({this.grace = const Duration(milliseconds: 400)}) {
    if (grace.isNegative) {
      throw ArgumentError.value(grace, 'grace', 'must not be negative');
    }
  }

  /// How long an unseen id keeps its state.
  final Duration grace;

  final Map<int, DateTime> _lastSeen = <int, DateTime>{};

  int get count => _lastSeen.length;

  Set<int> get ids => Set<int>.unmodifiable(_lastSeen.keys);

  void touch(int id, DateTime now) {
    _lastSeen[id] = now;
  }

  /// True when [id] was seen within [grace] of [now].
  bool contains(int id, DateTime now) {
    final DateTime? seen = _lastSeen[id];
    if (seen == null) return false;
    return now.difference(seen) <= grace;
  }

  /// Drops every id older than [grace] and returns the ids that were dropped.
  /// The caller uses the returned list to clear those ids' sessions.
  List<int> prune(DateTime now) {
    final List<int> dropped = <int>[];
    _lastSeen.removeWhere((int id, DateTime seen) {
      if (now.difference(seen) > grace) {
        dropped.add(id);
        return true;
      }
      return false;
    });
    return dropped;
  }

  void clear() {
    _lastSeen.clear();
  }
}
