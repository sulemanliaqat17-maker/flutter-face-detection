/// Majority vote over a fixed run of scored frames.
///
/// The rule is the one the thresholds were measured with: after ten scored
/// frames, five live votes are enough for a pass. The window only counts
/// frames that belong to the same face: callers [reset] it whenever the face is
/// lost, rejected for distance, skipped for quality, or replaced by another
/// tracking id, so votes from different scenes can never add up to a verdict.
class DecisionWindow {
  DecisionWindow({this.frames = 10});

  final int frames;
  final List<bool> _votes = [];
  final List<double> _scores = [];
  int? _trackId;

  int get length => _votes.length;

  /// Live votes collected so far, used to decide whether this face is worth an
  /// identity pass before the window closes.
  int get liveVotes => _votes.where((bool v) => v).length;

  void reset() {
    _votes.clear();
    _scores.clear();
    _trackId = null;
  }

  /// Records one scored frame. Returns the verdict when the window closes.
  /// Trimmed mean of [scores]: drops the lowest and highest 20 % (2 of 10)
  /// and averages the rest, so one blurred or glare frame cannot decide.
  static double trimmedMean(List<double> scores) {
    final List<double> s = List<double>.from(scores)..sort();
    final int cut = (s.length * 0.2).floor();
    final List<double> mid = s.sublist(cut, s.length - cut);
    return mid.reduce((a, b) => a + b) / mid.length;
  }

  ({bool real, int liveVotes, int frames})? add(bool live,
      {int? trackId, double? score, double? threshold}) {
    // ML Kit keeps a tracking id stable for as long as it follows one face.
    // A new id mid-window means a different person stepped in, so the votes
    // already collected describe someone else.
    if (_trackId != null && trackId != null && trackId != _trackId) {
      _votes.clear();
      _scores.clear();
    }
    _trackId = trackId;
    _votes.add(live);
    if (score != null) _scores.add(score);
    if (_votes.length < frames) return null;
    final liveVotes = _votes.where((v) => v).length;
    // With per-frame scores the window decides on their trimmed mean
    // (held-out ISO: worst-case APCER 8.4 % -> 4.7 %, BPCER 10.9 % -> 10.7 %
    // at 0.36). Without them it is the original majority vote.
    final bool useScores = threshold != null && _scores.length == _votes.length;
    final verdict = (
      real: useScores
          ? trimmedMean(_scores) >= threshold
          : liveVotes * 2 >= _votes.length,
      liveVotes: liveVotes,
      frames: _votes.length,
    );
    _votes.clear();
    _scores.clear();
    return verdict;
  }
}
