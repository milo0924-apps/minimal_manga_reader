import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/ui/widgets/global_back_input_scope.dart';

void main() {
  group('GlobalBackInputScope (Keyboard, Mouse & Browser Back navigation)', () {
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
        'Multi-level stack pops ONE page at a time (never jumps to Home) and deduplicates cross-source Back events',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      var fakeNow = DateTime(2026, 12, 18, 1, 0, 0);

      Future<void> pushReaderFromDetail(BuildContext context) {
        return Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(
              body: Center(child: Text('READER_PAGE')),
            ),
          ),
        );
      }

      Future<void> pushDetailFromHome(BuildContext context) {
        return Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (detailCtx) => Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('DETAIL_PAGE'),
                    ElevatedButton(
                      key: const ValueKey('open_reader_btn'),
                      onPressed: () => pushReaderFromDetail(detailCtx),
                      child: const Text('Open Reader'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(
        GlobalBackInputScope(
          navigatorKey: navKey,
          clock: () => fakeNow,
          child: MaterialApp(
            navigatorKey: navKey,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('HOME_PAGE'),
                      ElevatedButton(
                        key: const ValueKey('open_detail_btn'),
                        onPressed: () => pushDetailFromHome(context),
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
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      // Navigate 2 levels deep: HOME -> DETAIL -> READER
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open_reader_btn')));
      await tester.pumpAndSettle();
      expect(find.text('READER_PAGE'), findsOneWidget);

      // 1. Mouse side Back button pops ONLY READER -> lands on DETAIL (not HOME!)
      final mouse = TestPointer(10, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        mouse.down(const Offset(200, 200), buttons: kBackMouseButton),
      );
      await tester.sendEventToBinding(mouse.up());
      await tester.pumpAndSettle();
      expect(find.text('DETAIL_PAGE'), findsOneWidget);
      expect(find.text('HOME_PAGE'), findsNothing);

      // 2nd Mouse Back pops DETAIL -> lands on HOME
      fakeNow = fakeNow.add(const Duration(seconds: 1));
      await tester.sendEventToBinding(
        mouse.down(const Offset(200, 200), buttons: kBackMouseButton),
      );
      await tester.sendEventToBinding(mouse.up());
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      // 2. Cross-source dedup: BrowserBack keydown immediately followed by
      // browser popRoute (within 40ms) MUST pop ONLY ONE page (READER -> DETAIL).
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open_reader_btn')));
      await tester.pumpAndSettle();
      expect(find.text('READER_PAGE'), findsOneWidget);

      fakeNow = fakeNow.add(const Duration(seconds: 1));
      await tester.sendKeyEvent(
        LogicalKeyboardKey.browserBack,
        platform: 'windows',
      );
      // Simulate Chrome firing native popstate -> popRoute 40ms later.
      fakeNow = fakeNow.add(const Duration(milliseconds: 40));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('DETAIL_PAGE'), findsOneWidget);
      expect(find.text('HOME_PAGE'), findsNothing);

      // 3. System / Browser popRoute after dedup window pops DETAIL -> HOME cleanly.
      fakeNow = fakeNow.add(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      // 4. Alt + ArrowLeft pops ONE page at a time (READER -> DETAIL -> HOME).
      await tester.tap(find.byKey(const ValueKey('open_detail_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open_reader_btn')));
      await tester.pumpAndSettle();

      fakeNow = fakeNow.add(const Duration(seconds: 1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('DETAIL_PAGE'), findsOneWidget);

      fakeNow = fakeNow.add(const Duration(seconds: 1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('HOME_PAGE'), findsOneWidget);

      // 5. Backspace respects TextField focus.
      await tester.tap(find.byKey(const ValueKey('open_input_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detail_text_field')), findsOneWidget);

      fakeNow = fakeNow.add(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detail_text_field')), findsOneWidget);
    });

    testWidgets(
        'Root PopScope tab history steps back one tab at a time via Back',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final hasTabHistory = ValueNotifier<bool>(false);
      var fakeNow = DateTime(2026, 12, 18, 2, 0, 0);

      await tester.pumpWidget(
        GlobalBackInputScope(
          navigatorKey: navKey,
          canHandleRootBack: () => hasTabHistory.value,
          clock: () => fakeNow,
          child: MaterialApp(
            navigatorKey: navKey,
            home: _FakeTabbedHome(hasTabHistory: hasTabHistory),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('TAB_0'), findsOneWidget);

      // Switch Tab 0 -> Tab 1 -> Tab 2
      await tester.tap(find.byKey(const ValueKey('go_tab_1')));
      await tester.pumpAndSettle();
      expect(find.text('TAB_1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('go_tab_2')));
      await tester.pumpAndSettle();
      expect(find.text('TAB_2'), findsOneWidget);
      expect(hasTabHistory.value, isTrue);

      // 1st Back returns Tab 2 -> Tab 1
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('TAB_1'), findsOneWidget);
      expect(hasTabHistory.value, isTrue);

      // 2nd Back returns Tab 1 -> Tab 0
      fakeNow = fakeNow.add(const Duration(seconds: 1));
      await tester.sendKeyEvent(
        LogicalKeyboardKey.browserBack,
        platform: 'windows',
      );
      await tester.pumpAndSettle();
      expect(find.text('TAB_0'), findsOneWidget);
      expect(hasTabHistory.value, isFalse);

      hasTabHistory.dispose();
    });
  });
}

class _FakeTabbedHome extends StatefulWidget {
  const _FakeTabbedHome({required this.hasTabHistory});

  final ValueNotifier<bool> hasTabHistory;

  @override
  State<_FakeTabbedHome> createState() => _FakeTabbedHomeState();
}

class _FakeTabbedHomeState extends State<_FakeTabbedHome> {
  int _tab = 0;
  final List<int> _history = <int>[];

  void _select(int next) {
    if (next == _tab) return;
    setState(() {
      _history.add(_tab);
      _tab = next;
    });
    widget.hasTabHistory.value = _history.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _history.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _history.isEmpty) return;
        setState(() {
          _tab = _history.removeLast();
        });
        widget.hasTabHistory.value = _history.isNotEmpty;
      },
      child: Scaffold(
        body: Column(
          children: [
            Text('TAB_$_tab'),
            ElevatedButton(
              key: const ValueKey('go_tab_1'),
              onPressed: () => _select(1),
              child: const Text('Tab 1'),
            ),
            ElevatedButton(
              key: const ValueKey('go_tab_2'),
              onPressed: () => _select(2),
              child: const Text('Tab 2'),
            ),
          ],
        ),
      ),
    );
  }
}
