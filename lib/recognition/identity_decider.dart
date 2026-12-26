import 'embedding_codec.dart';

/// One registered identity: a name and every embedding captured for it.
class GalleryEntry {
  GalleryEntry({
    required this.id,
    required this.name,
    required this.samples,
    this.relit = const <List<double>>[],
  });

  final int id;
  final String name;
  final List<List<double>> samples;

  /// Relit copies of the registration (v2.17.8). Compared like samples, but
  /// kept out of the centroid and out of learning.
  final List<List<double>> relit;

  late final List<double> centroid = EmbeddingCodec.centroid(samples);

  /// Best similarity of [probe] to this identity's gallery. Max-over-samples
  /// is used rather than the centroid: one beard, one pair of glasses or one
  /// angle should be enough to keep recognising a person, and averaging would
  /// pull every such variant towards a face that resembles none of them.
  double score(List<double> probe) {
    double best = -1.0;
    for (final List<double> sample in samples) {
      final double s = EmbeddingCodec.cosine(probe, sample);
      if (s > best) best = s;
    }
    if (centroid.isNotEmpty) {
      final double s = EmbeddingCodec.cosine(probe, centroid);
      if (s > best) best = s;
    }
    for (final List<double> r in relit) {
      if (r.length != probe.length) continue;
      final double s = EmbeddingCodec.cosine(probe, r);
      if (s > best) best = s;
    }
    return best;
  }
}

/// Result of comparing one probe against the whole gallery.
class MatchOutcome {
  const MatchOutcome({
    required this.entry,
    required this.best,
    required this.second,
    required this.accepted,
  });

  /// Best identity, or null when nothing is registered.
  final GalleryEntry? entry;

  /// Best similarity to any identity.
  final double best;

  /// Best similarity to the strongest *other* identity.
  final double second;

  /// True when the best identity clears both the absolute threshold and the
  /// separation rule. A high score with no separation is a gallery of look-
  /// alikes, not a recognition.
  final bool accepted;

  static const MatchOutcome none =
      MatchOutcome(entry: null, best: -1.0, second: -1.0, accepted: false);
}

/// Thresholds calibrated on the shipped identity model.
///
/// Measured by `training/identity_calibration.py` with `face_net_512.tflite`
/// and [-1, 1] input on the 17 CASIA subjects on disk (5 enrol frames, every
/// later frame a probe, 266 genuine and 4,256 impostor trials, score = max
/// over samples and the centroid): genuine mean 0.910 / p5 0.813, impostor
/// p99.9 0.739 / max 0.753. At [accept] the single-frame FAR is 0.05 % and FRR
/// 2.3 % on the score alone; adding the separation rule moves FRR to 3.4 % and
/// leaves zero impostors accepted, which is the intended trade: a second try is
/// cheap, a wrong name is not. At the old hard-coded 0.8 the FRR is 4.1 % and,
/// more importantly, no margin is required at all, so a second person can be
/// claimed by whichever row the database returned first.
///
/// v2.15: [accept] 0.75 -> 0.70. CASIA is one session, one camera, no
/// glasses; on ROSE (19 people, with/without glasses, several phones and
/// sessions; 5 registration frames, 10-frame check-ins, 6-of-10 vote rule with
/// the margin) 0.75 recognised only 87.2 % of check-ins (79.4 % with glasses).
/// At 0.70: 93.0 % (92.2 % with glasses), still 0 of 14,922 impostor check-ins
/// against enrolled people accepted; an unregistered person was accepted as
/// one of 18 enrolled people in 1.6 % of check-ins (0.5 % at 0.75).
class IdentityThresholds {
  const IdentityThresholds({
    this.accept = 0.40, // v2.2.1: 0.45 -> 0.40. Samsung A16 check-ins in hard light scored 0.43-0.53 (half rejected). FairFace impostor pairs (1.12M, ArcFace MBF): 0.014 % >= 0.40 per frame; 5-of-10 votes + margin on top.
    this.reject = 0.30, // v2.17.2 ArcFace (was 0.55)
    this.margin = 0.08,
    this.window = 10,
    this.confirmVotes = 5, // v2.17: 6 -> 5 (ROSE: 93.0% -> 93.5%, glasses 92.2% -> 93.3%, still 0 wrong person)
    this.recentAgreement = 3,
  });

  /// Similarity a probe must reach to be a candidate for an identity.
  final double accept;

  /// A runner-up below this cannot make the best match ambiguous on its own.
  final double reject;

  /// Required lead of the best identity over the runner-up.
  final double margin;

  /// Scored frames kept per face.
  final int window;

  /// Votes one identity needs inside [window] before it is confirmed.
  final int confirmVotes;

  /// The most recent votes must all agree with the confirmed identity.
  final int recentAgreement;
}

/// Best match for a probe across all identities.
MatchOutcome matchGallery(
  List<double> probe,
  List<GalleryEntry> gallery,
  IdentityThresholds thresholds,
) {
  if (gallery.isEmpty) return MatchOutcome.none;
  GalleryEntry? bestEntry;
  double best = -1.0;
  double second = -1.0;
  for (final GalleryEntry entry in gallery) {
    final double s = entry.score(probe);
    if (s > best) {
      second = best;
      best = s;
      bestEntry = entry;
    } else if (s > second) {
      second = s;
    }
  }
  final bool accepted = bestEntry != null &&
      best >= thresholds.accept &&
      (best - second >= thresholds.margin || second < thresholds.reject);
  return MatchOutcome(
    entry: accepted ? bestEntry : null,
    best: best,
    second: second,
    accepted: accepted,
  );
}

enum IdentityStatus { pending, confirmed, unknown }

class IdentityDecision {
  const IdentityDecision({
    required this.status,
    this.identityId,
    this.name,
    required this.best,
    required this.second,
    required this.votes,
    required this.frames,
  });

  final IdentityStatus status;
  final int? identityId;
  final String? name;
  final double best;
  final double second;
  final int votes;
  final int frames;
}

/// Per-face identity voting.
///
/// One instance belongs to one tracking id. It is discarded when the track
/// disappears, so no identity can be carried from one face to the next. Each
/// frame contributes exactly one fresh embedding; a name is only returned once
/// enough consecutive frames independently agree, and any run of fresh
/// evidence for a different identity wipes the window instead of being
/// outvoted by history.
class IdentityVoteSession {
  IdentityVoteSession({this.thresholds = const IdentityThresholds()});

  final IdentityThresholds thresholds;

  final List<int?> _votes = [];
  MatchOutcome _last = MatchOutcome.none;

  int get frames => _votes.length;

  MatchOutcome get lastMatch => _last;

  void reset() {
    _votes.clear();
    _last = MatchOutcome.none;
  }

  /// Records one frame's match and returns the current decision.
  IdentityDecision add(MatchOutcome outcome, {required int frameCount}) {
    _last = outcome;

    final int? acceptedId = outcome.entry?.id;
    if (acceptedId != null) {
      // Three consecutive frames pointing at a different identity mean a
      // different person is in this track: the earlier votes describe someone
      // else and must not keep a stale name alive.
      final int n = _votes.length;
      if (n >= 2 &&
          _votes[n - 1] == acceptedId &&
          _votes[n - 2] == acceptedId &&
          _votes.any((int? v) => v != null && v != acceptedId)) {
        _votes.clear();
      }
      _votes.add(acceptedId);
    } else {
      _votes.add(null);
    }
    if (_votes.length > thresholds.window) {
      _votes.removeAt(0);
    }

    // Confirmed only when one identity owns enough votes *and* the newest
    // frames agree with it. Old votes can never override newer evidence.
    final int recent = thresholds.recentAgreement;
    final List<int> tail = _votes
        .sublist(_votes.length >= recent ? _votes.length - recent : 0)
        .whereType<int>()
        .toList();
    if (tail.length == recent &&
        tail.every((int v) => v == tail.first)) {
      final int id = tail.first;
      final int count = _votes.where((int? v) => v == id).length;
      if (count >= thresholds.confirmVotes) {
        return IdentityDecision(
          status: IdentityStatus.confirmed,
          identityId: id,
          name: _last.entry?.name,
          best: _last.best,
          second: _last.second,
          votes: count,
          frames: frameCount,
        );
      }
    }

    final bool exhausted = _votes.length >= thresholds.window;
    return IdentityDecision(
      status: exhausted ? IdentityStatus.unknown : IdentityStatus.pending,
      best: _last.best,
      second: _last.second,
      votes: _votes.where((int? v) => v != null).length,
      frames: frameCount,
    );
  }
}
