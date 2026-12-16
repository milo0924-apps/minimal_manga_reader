import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/ui/widgets/no_wheel_zoom_interactive_viewer.dart';

void main() {
  group('NoWheelZoomInteractiveViewer mouse wheel regression', () {
    testWidgets(
        'scrolling mouse wheel UP or DOWN never zooms in Webtoon ListView or side margins',
        (tester) async {
      final transformController = TransformationController();
      final scrollController = ScrollController();

      addTearDown(() {
        transformController.dispose();
        scrollController.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoWheelZoomInteractiveViewer(
              transformationController: transformController,
              minScale: 1.0,
              maxScale: 4.0,
              panEnabled: false,
              onMouseWheelScroll: (scroll) {
                if (!scrollController.hasClients) return;
                final pos = scrollController.position;
                final target = (pos.pixels + scroll.scrollDelta.dy)
                    .clamp(0.0, pos.maxScrollExtent);
                scrollController.jumpTo(target);
              },
              child: Center(
                child: SizedBox(
                  width: 400,
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: 20,
                    itemBuilder: (_, i) => SizedBox(
                      height: 300,
                      child: Center(child: Text('Page $i')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pointer = TestPointer(1, PointerDeviceKind.mouse);

      // 1. Scroll UP right at top (pixels == 0) inside column: must NOT zoom!
      await tester.sendEventToBinding(pointer.hover(const Offset(400, 300)));
      await tester.sendEventToBinding(
        pointer.scroll(const Offset(0, -120)),
      );
      await tester.pumpAndSettle();
      expect(transformController.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));

      // 2. Scroll DOWN then UP inside column: scrolls smoothly with zero zoom.
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 240)));
      await tester.pumpAndSettle();
      expect(scrollController.offset, greaterThan(0));
      expect(transformController.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -180)));
      await tester.pumpAndSettle();
      expect(scrollController.offset, lessThan(240));
      expect(transformController.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));

      // 3. Move pointer into black side margin (50, 300), scroll DOWN then UP.
      await tester.sendEventToBinding(pointer.hover(const Offset(50, 300)));
      final beforeMargin = scrollController.offset;
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 200)));
      await tester.pumpAndSettle();
      expect(scrollController.offset, greaterThan(beforeMargin));
      expect(transformController.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -150)));
      await tester.pumpAndSettle();
      expect(transformController.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));
    });

    testWidgets(
        'scrolling mouse wheel UP/DOWN in Manga page mode invokes wheel step callback without zooming',
        (tester) async {
      final transformController = TransformationController();
      addTearDown(transformController.dispose);
      final steps = <int>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoWheelZoomInteractiveViewer(
              transformationController: transformController,
              minScale: 1.0,
              maxScale: 4.0,
              panEnabled: false,
              onMouseWheelScroll: (scroll) {
                steps.add(scroll.scrollDelta.dy < 0 ? -1 : 1);
              },
              child: const SizedBox.expand(
                child: Center(child: Text('Manga Page 1')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pointer = TestPointer(2, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(400, 300)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pumpAndSettle();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pumpAndSettle();

      expect(steps, [-1, 1]);
      expect(transformController.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));
    });
  });
}
