import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/ui/widgets/no_wheel_zoom_interactive_viewer.dart';
import 'package:minimal_manga_reader/ui/widgets/reader_zoomable_page.dart';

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

    testWidgets(
        '2-finger pinch-to-zoom works from 1.0x even when panEnabled is false (Webtoon & Manga)',
        (tester) async {
      final transformController = TransformationController();
      final scrollController = ScrollController();
      var multiTouch = false;

      addTearDown(() {
        transformController.dispose();
        scrollController.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: NoWheelZoomInteractiveViewer(
                transformationController: transformController,
                minScale: 1.0,
                maxScale: 4.0,
                panEnabled: false,
                onMultiTouchChanged: (m) => setState(() => multiTouch = m),
                child: Center(
                  child: SizedBox(
                    width: 400,
                    child: ListView.builder(
                      controller: scrollController,
                      physics: multiTouch
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      itemCount: 10,
                      itemBuilder: (_, i) => SizedBox(
                        height: 300,
                        child: Center(child: Text('Webtoon $i')),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Simulate 2-finger pinch-out starting from 1.0x with panEnabled == false.
      final finger1 = await tester.startGesture(const Offset(360, 300));
      final finger2 = await tester.startGesture(const Offset(440, 300));
      await tester.pump();

      await finger1.moveTo(const Offset(260, 300));
      await finger2.moveTo(const Offset(540, 300));
      await tester.pump();

      await finger1.up();
      await finger2.up();
      await tester.pumpAndSettle();

      expect(
        transformController.value.getMaxScaleOnAxis(),
        greaterThan(1.4),
      );
    });

    testWidgets(
        'ReaderZoomablePage with enableDoubleTapZoom: false disables double-tap zoom while preserving 2-finger pinch zoom',
        (tester) async {
      bool zoomedState = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderZoomablePage(
              imageUrl: '',
              headers: const {},
              pageNumber: 1,
              enableDoubleTapZoom: false,
              onZoomChanged: (zoomed) => zoomedState = zoomed,
            ),
          ),
        ),
      );
      await tester.pump();

      // 1. Double-tap must NOT zoom when enableDoubleTapZoom is false.
      await tester.tapAt(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(zoomedState, isFalse);

      // 2. 2-finger pinch-out MUST still zoom smoothly!
      final finger1 = await tester.startGesture(const Offset(360, 300));
      final finger2 = await tester.startGesture(const Offset(440, 300));
      await tester.pump();

      await finger1.moveTo(const Offset(240, 300));
      await finger2.moveTo(const Offset(560, 300));
      await tester.pump();

      await finger1.up();
      await finger2.up();
      await tester.pump(const Duration(milliseconds: 200));

      expect(zoomedState, isTrue);
    });
  });
}
