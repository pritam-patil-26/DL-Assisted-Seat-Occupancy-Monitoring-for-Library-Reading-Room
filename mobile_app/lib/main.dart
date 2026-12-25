import 'package:flutter/material.dart';

import 'core/app_settings.dart';
import 'core/app_theme.dart';
import 'screens/home_shell.dart';
import 'services/library_api_service.dart';
import 'services/secure_credential_storage.dart';
import 'services/settings_storage.dart';
import 'state/librarian_controller.dart';
import 'state/occupancy_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LibraryOccupancyApp());
}

class LibraryOccupancyApp extends StatefulWidget {
  const LibraryOccupancyApp({
    super.key,
    this.controller,
    this.librarianController,
  });

  /// Optional controller injection for widget tests.
  final OccupancyController? controller;
  final LibrarianController? librarianController;

  @override
  State<LibraryOccupancyApp> createState() => _LibraryOccupancyAppState();
}

class _LibraryOccupancyAppState extends State<LibraryOccupancyApp> {
  late final bool _ownsOccupancyController;
  late final bool _ownsLibrarianController;
  late final LibraryApiService? _apiService;
  late final OccupancyController _occupancyController;
  late final LibrarianController _librarianController;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _ownsOccupancyController = false;
      _apiService = null;
      _occupancyController = widget.controller!;
    } else {
      _ownsOccupancyController = true;
      final service = LibraryApiService(baseUrl: AppSettings.defaultBaseUrl);
      _apiService = service;
      _occupancyController = OccupancyController(
        apiService: service,
        storage: SettingsStorage(),
      );
      _occupancyController.initialize();
    }

    if (widget.librarianController != null) {
      _ownsLibrarianController = false;
      _librarianController = widget.librarianController!;
    } else {
      _ownsLibrarianController = true;
      _librarianController = LibrarianController(
        occupancyController: _occupancyController,
        credentialStorage: SecureCredentialStorage(),
      );
      _librarianController.initialize();
    }
  }

  @override
  void dispose() {
    if (_ownsLibrarianController) {
      _librarianController.dispose();
    }
    if (_ownsOccupancyController) {
      _occupancyController.dispose();
      _apiService?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Library Seat Occupancy',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      home: HomeShell(
        occupancyController: _occupancyController,
        librarianController: _librarianController,
      ),
    );
  }
}
