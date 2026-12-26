import 'package:face_detection_app/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The camera screens' oval must never run under the top bar, the
/// instruction or the bottom panel, on any phone size or font scale.
void main() {
  // logical sizes of 720x1520@280, 720x1612@300, 1080x2400@420,
  // 1080x2340@440 and 1440x3200@560
  const sizes = <Size>[
    Size(411, 868), Size(384, 859), Size(411, 914), Size(393, 851),
  ];
  const keyTop = Key('top'), keyHeader = Key('header'), keyBottom = Key('bottom');

  for (final Size size in sizes) {
    for (final double scale in [1.0, 1.3]) {
      testWidgets('oval clear of everything at $size x$scale', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final oval = ValueNotifier<Rect>(Rect.zero);
        await tester.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
                padding: const EdgeInsets.only(top: 32, bottom: 48)),
            child: Scaffold(
              body: OvalCameraLayout(
                oval: oval,
                gap: 30,
                sideGap: 30,
                top: const SizedBox(key: keyTop, height: 32 + 52),
                // roughly the check-in instruction: title + two-line subtitle
                header: SizedBox(key: keyHeader, height: 12 + 80 * scale),
                bottom: SizedBox(key: keyBottom, height: 230 * scale + 48),
              ),
            ),
          ),
        ));
        final Rect r = oval.value;
        final Rect top = tester.getRect(find.byKey(keyTop));
        final Rect header = tester.getRect(find.byKey(keyHeader));
        final Rect bottom = tester.getRect(find.byKey(keyBottom));
        expect(r.height, greaterThan(150));
        expect(r.top - 30, greaterThanOrEqualTo(header.bottom - 0.01));
        expect(header.top, greaterThanOrEqualTo(top.bottom - 0.01));
        expect(r.bottom + 30, lessThanOrEqualTo(bottom.top + 0.01));
        expect(r.left, greaterThanOrEqualTo(30 - 0.01));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
