import 'package:flutter/material.dart';

import '../state/librarian_controller.dart';
import '../state/occupancy_controller.dart';
import 'librarian_dashboard_screen.dart';
import 'student_dashboard_screen.dart';

/// Root Material 3 shell hosting the Student Dashboard and Librarian Portal.
///
/// Uses [IndexedStack] so switching tabs preserves scroll state and keeps the
/// existing Student Dashboard behavior untouched.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.occupancyController,
    required this.librarianController,
  });

  final OccupancyController occupancyController;
  final LibrarianController librarianController;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          StudentDashboardScreen(controller: widget.occupancyController),
          LibrarianDashboardScreen(controller: widget.librarianController),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school_rounded),
            label: 'Student',
          ),
          NavigationDestination(
            icon: Icon(Icons.admin_panel_settings_outlined),
            selectedIcon: Icon(Icons.admin_panel_settings_rounded),
            label: 'Librarian',
          ),
        ],
      ),
    );
  }
}
