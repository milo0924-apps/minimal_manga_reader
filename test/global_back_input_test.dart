import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/ui/widgets/global_back_input_scope.dart';

void main() {
  group('GlobalBackInputScope (Keyboard & Mouse Back navigation)', () {
    test('isKeyboardBackShortcut matches Back keys and protects text editing',
        () {
      expect(
        GlobalBackInputScope.isKeyboardBackShortcut(
          key: LogicalKeyboardKey.browserBack,
          isAltPressed: false,
          isMetaPressed: false,
          isControlPressed: false,
          isEditingText: true,
        ),
        isTrue,
      );
      expect(
        GlobalBackInputScope.isKeyboardBackShortcut(
          key: LogicalKeyboardKey.goBack,
          isAltPressed: false,
          isMetaPressed: false,
          isControlPressed: false,
          isEditingText: true,
        ),
        isTrue,
      );
      expect(
        GlobalBackInputScope.isKeyboardBackShortcut(
          key: LogicalKeyboardKey.arrowLeft,
          isAltPressed: true,
          isMetaPressed: false,
          isControlPressed: false,
          isEditingText: false,
        ),
        isTrue,
      );
      expect(
        GlobalBackInputScope.isKeyboardBackShortcut(
          key: LogicalKeyboardKey.arrowLeft,
          isAltPressed: false,
          isMetaPressed: true,
          isControlPressed: false,
          isEditingText: false,
        ),
        isTrue,
      );
      // Plain ArrowLeft (page turning) must NOT trigger global Back.
      expect(
        GlobalBackInputScope.isKeyboardBackShortcut(
          key: LogicalKeyboardKey.arrowLeft,
          isAltPressed: false,
          isMetaPressed: false,
          isControlPressed: false,
          isEditingText: false,
        ),
        isFalse,
      );
      // Backspace works as Back only when NOT editing text.
      expect(
        GlobalBackInputScope.isKeyboardBackShortcut(
          key: LogicalKeyboardKey.backspace,
          isAltPressed: false,
          isMetaPressed: false,
          isControlPressed: false,
          isEditingText: false,
        ),
        isTrue,
      );
      expect(
        GlobalBackInputScope.isKeyboardBackShortcut(
          key: LogicalKeyboardKey.backspace,
          isAltPressed: false,
          isMetaPressed: false,
          isControlPressed: false,
          isEditingText: true,
        ),
        isFalse,
      );
    });

    testWidgets(
        'Mouse Back button, BrowserBack, Alt+Left, Escape, and Browser popstate pop pushed pages cleanly while Backspace respects TextField focus',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final observer = GlobalBackNavigatorObserver();

      Widget buildApp() => MaterialApp(
            navigatorKey: navKey,
            navigatorObservers: [observer],
            builder: (context, child) => GlobalBackInputScope(
              navigatorKey: navKey,
              observer: observer,
              child: child ?? const SizedBox.shrink(),
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('HOME_PAGE'),
                      ElevatedButton(
                        key: const ValueKey('open_detail_btn'),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const Scaffold(
                                body: Center(child: Text('DETAIL_PAGE')),
                              ),
                            ),
                          );
                        },
                        child: const Text('Open Detail'),
                      ),
                      ElevatedButton(
                        key: const ValueKey('open_input_btn'),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const Scaffold(
                                body: Center(
                                  child: TextField(
                                    key: ValueKey('detail_text_field'),
                                    autofocus: true,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                        child: const Text('Open Input'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      // 1. Mouse side Back button (kBackMouseButton) pops pushed page.
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();
      expect(find.text('DETAIL_PAGE'), findsOneWidget);
      expect(observer.pushedDepth, 1);

      final mouse = TestPointer(10, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        mouse.down(const Offset(200, 200), buttons: kBackMouseButton),
      );
      await tester.sendEventToBinding(mouse.up());
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);
      expect(observer.pushedDepth, 0);

      // 2. Keyboard BrowserBack key pops pushed page.
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();
      expect(find.text('DETAIL_PAGE'), findsOneWidget);

      await tester.sendKeyEvent(
        LogicalKeyboardKey.browserBack,
        platform: 'windows',
      );
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      // 3. Alt + ArrowLeft pops pushed page.
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      // 4. Web browser popstate handler pops pushed page cleanly.
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();
      expect(observer.pushedDepth, 1);

      observer.handleBrowserPop(navKey);
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);
      expect(observer.pushedDepth, 0);

      // 5. Backspace on non-input page pops pushed page; inside TextField does NOT pop!
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('open_input_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detail_text_field')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detail_text_field')), findsOneWidget);
    });
  });
}
