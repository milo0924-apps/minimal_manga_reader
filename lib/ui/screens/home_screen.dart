import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/settings_provider.dart';
import 'bookshelf_screen.dart';
import 'history_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final isNovelMode = context.watch<SettingsProvider>().isNovelMode;

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          const BookshelfScreen(),
          const HistoryScreen(),
          SearchScreen(isActive: _currentIndex == 2),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() => _currentIndex = index);
        },
        destinations: [
          NavigationDestination(
            icon: Icon(
              isNovelMode
                  ? Icons.auto_stories_outlined
                  : Icons.bookmarks_outlined,
            ),
            selectedIcon: Icon(
              isNovelMode
                  ? Icons.auto_stories_rounded
                  : Icons.bookmarks_rounded,
            ),
            label: isNovelMode ? '小說書架' : '書架',
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history_rounded),
            label: isNovelMode ? '小說歷史' : '歷史',
          ),
          NavigationDestination(
            icon: const Icon(Icons.search_outlined),
            selectedIcon: const Icon(Icons.search_rounded),
            label: isNovelMode ? '搜小說' : '搜尋',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: '設定',
          ),
        ],
      ),
    );
  }
}
