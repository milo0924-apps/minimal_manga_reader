import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/ui/widgets/manga_cover_image.dart';
import 'package:minimal_manga_reader/ui/widgets/manga_page_image.dart';
import 'package:minimal_manga_reader/ui/widgets/scroll_to_top_fab.dart';

void main() {
  testWidgets(
      'ScrollToTopFab appears after scrolling down and smoothly returns to offset 0',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          floatingActionButton: ScrollToTopFab(
            controller: controller,
            showOffset: 300,
            buttonKey: const ValueKey('test_top_fab'),
          ),
          body: ListView.builder(
            controller: controller,
            itemCount: 40,
            itemBuilder: (_, i) => SizedBox(
              height: 100,
              child: Text('Item $i'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially hidden at top.
    final opacityAtTop = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity),
    );
    expect(opacityAtTop.opacity, 0.0);

    // Scroll down past threshold.
    controller.jumpTo(900);
    await tester.pumpAndSettle();

    final opacityScrolled = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity),
    );
    expect(opacityScrolled.opacity, 1.0);

    // Tap FAB -> scrolls back to 0 and hides again.
    await tester.tap(find.byKey(const ValueKey('test_top_fab')));
    await tester.pumpAndSettle();

    expect(controller.position.pixels, 0.0);
    final opacityAfterTap = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity),
    );
    expect(opacityAfterTap.opacity, 0.0);
  });

  testWidgets(
      'MangaPageImage and MangaCoverImage default to FilterQuality.medium to prevent screentone Moire',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 120,
                height: 160,
                child: MangaPageImage(
                  imageUrl: 'https://example.com/page1.jpg',
                  headers: {},
                  memCacheWidth: 300,
                ),
              ),
              SizedBox(
                width: 120,
                height: 160,
                child: MangaCoverImage(
                  imageUrl: 'https://example.com/cover1.jpg',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final cachedImages = tester
        .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
        .toList();
    expect(cachedImages, hasLength(2));
    expect(cachedImages[0].filterQuality, FilterQuality.medium);
    expect(cachedImages[0].memCacheWidth, 300);
    expect(cachedImages[1].filterQuality, FilterQuality.medium);
  });
}
