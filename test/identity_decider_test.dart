import 'package:face_detection_app/recognition/identity_decider.dart';
import 'package:flutter_test/flutter_test.dart';

GalleryEntry entry(int id, String name, List<List<double>> samples) =>
    GalleryEntry(id: id, name: name, samples: samples);

/// A vector close to `base` (cosine ~0.95 for small delta).
List<double> near(List<double> base, double delta) =>
    [base[0], base[1] + delta, base[2], base[3]];

void main() {
  final List<double> a1 = [1.0, 0.0, 0.0, 0.0];
  final List<double> b1 = [0.0, 1.0, 0.0, 0.0];

  group('matchGallery', () {
    test('nothing registered means no match', () {
      final MatchOutcome m =
          matchGallery(a1, const [], const IdentityThresholds());
      expect(m.entry, isNull);
      expect(m.accepted, isFalse);
    });

    test('a clear same-person probe is accepted', () {
      final MatchOutcome m = matchGallery(
        near(a1, 0.05),
        [entry(1, 'Suleman', [a1])],
        const IdentityThresholds(),
      );
      expect(m.accepted, isTrue);
      expect(m.entry?.name, 'Suleman');
    });

    test('an unregistered person is not accepted', () {
      final MatchOutcome m = matchGallery(
        [0.4, 0.4, 0.8, 0.2],
        [entry(1, 'Suleman', [a1]), entry(2, 'Ali', [b1])],
        const IdentityThresholds(),
      );
      expect(m.accepted, isFalse);
      expect(m.entry, isNull);
    });

    test('two close identities are ambiguous even if both are high', () {
      final MatchOutcome m = matchGallery(
        [1.0, 0.02, 0.0, 0.0],
        [
          entry(1, 'A', [[1.0, 0.0, 0.0, 0.0]]),
          entry(2, 'B', [[0.98, 0.05, 0.0, 0.0]]),
        ],
        const IdentityThresholds(),
      );
      expect(m.accepted, isFalse,
          reason: 'a 0.02 lead is inside the measured look-alike margin');
    });

    test('any sample of a gallery can carry the match', () {
      final MatchOutcome m = matchGallery(
        near(b1, 0.05),
        [
          entry(1, 'A', [a1, b1])
        ],
        const IdentityThresholds(),
      );
      expect(m.accepted, isTrue);
      expect(m.entry?.id, 1);
    });
  });

  group('IdentityVoteSession', () {
    MatchOutcome accept(GalleryEntry e) =>
        MatchOutcome(entry: e, best: 0.9, second: 0.5, accepted: true);
    const MatchOutcome reject =
        MatchOutcome(entry: null, best: 0.4, second: 0.2, accepted: false);

    test('needs five agreeing frames before it names anyone', () {
      // v2.17.0 lowered confirmVotes from 6 to 5 (see identity_decider.dart).
      final IdentityVoteSession s = IdentityVoteSession();
      final GalleryEntry e = entry(1, 'Suleman', [a1]);
      for (int i = 0; i < 4; i++) {
        final IdentityDecision d = s.add(accept(e), frameCount: i + 1);
        expect(d.status, IdentityStatus.pending);
        expect(d.name, isNull);
      }
      final IdentityDecision d = s.add(accept(e), frameCount: 5);
      expect(d.status, IdentityStatus.confirmed);
      expect(d.name, 'Suleman');
    });

    test('a window of rejected frames ends as unknown, not the last name', () {
      final IdentityVoteSession s = IdentityVoteSession();
      IdentityDecision d = const IdentityDecision(
        status: IdentityStatus.pending,
        best: 0,
        second: 0,
        votes: 0,
        frames: 0,
      );
      for (int i = 0; i < 10; i++) {
        d = s.add(reject, frameCount: i + 1);
      }
      expect(d.status, IdentityStatus.unknown);
      expect(d.name, isNull);
    });

    test('a different face in the same track wipes the old votes', () {
      final IdentityVoteSession s = IdentityVoteSession();
      final GalleryEntry a = entry(1, 'A', [a1]);
      final GalleryEntry b = entry(2, 'B', [b1]);
      for (int i = 0; i < 5; i++) {
        s.add(accept(a), frameCount: i + 1);
      }
      // Three consecutive frames of B are new evidence: A's five votes go.
      for (int i = 0; i < 3; i++) {
        final IdentityDecision d = s.add(accept(b), frameCount: 6 + i);
        expect(d.status, IdentityStatus.pending);
        expect(d.name, isNull, reason: 'B must not inherit A\'s name');
      }
      // The third B frame cleared A's votes and kept one B vote, so B
      // needs four more frames of its own.
      for (int i = 0; i < 3; i++) {
        final IdentityDecision d = s.add(accept(b), frameCount: 9 + i);
        expect(d.status, IdentityStatus.pending);
      }
      // The fifth B vote since the reset completes its own window.
      final IdentityDecision done = s.add(accept(b), frameCount: 12);
      expect(done.status, IdentityStatus.confirmed);
      expect(done.name, 'B');
    });

    test('one stray frame of another identity cannot cancel a confirmation', () {
      final IdentityVoteSession s = IdentityVoteSession();
      final GalleryEntry a = entry(1, 'A', [a1]);
      for (int i = 0; i < 6; i++) {
        s.add(accept(a), frameCount: i + 1);
      }
      final IdentityDecision d = s.add(reject, frameCount: 7);
      expect(d.status, IdentityStatus.pending,
          reason: 'after a rejected frame the most recent three no longer agree');
      final IdentityDecision back = s.add(accept(a), frameCount: 8);
      expect(back.status, IdentityStatus.pending);
    });

    test('reset forgets everything about the previous face', () {
      final IdentityVoteSession s = IdentityVoteSession();
      final GalleryEntry a = entry(1, 'A', [a1]);
      for (int i = 0; i < 6; i++) {
        s.add(accept(a), frameCount: i + 1);
      }
      s.reset();
      expect(s.frames, 0);
      expect(s.lastMatch.accepted, isFalse);
    });
  });
}
