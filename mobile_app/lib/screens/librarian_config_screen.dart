import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../models/library_config.dart';
import '../state/librarian_controller.dart';

/// Form screen for editing library name, total seating capacity, and grace
/// period through the protected `PUT /api/library/config` endpoint.
class LibrarianConfigScreen extends StatefulWidget {
  const LibrarianConfigScreen({
    super.key,
    required this.controller,
  });

  final LibrarianController controller;

  @override
  State<LibrarianConfigScreen> createState() => _LibrarianConfigScreenState();
}

class _LibrarianConfigScreenState extends State<LibrarianConfigScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _seatsController;
  late final TextEditingController _graceController;

  bool _isLoading = true;
  bool _hasChanges = false;
  String? _loadError;
  String? _feedbackMessage;
  bool _feedbackIsError = false;
  LibraryConfig? _initialConfig;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _seatsController = TextEditingController();
    _graceController = TextEditingController();
    _nameController.addListener(_recomputeDirty);
    _seatsController.addListener(_recomputeDirty);
    _graceController.addListener(_recomputeDirty);
    _loadInitialConfig();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _seatsController.dispose();
    _graceController.dispose();
    super.dispose();
  }

  void _populateFields(LibraryConfig cfg) {
    _initialConfig = cfg;
    _nameController.text = cfg.libraryName;
    _seatsController.text = '${cfg.totalSeats}';
    _graceController.text = cfg.gracePeriodSeconds ==
            cfg.gracePeriodSeconds.roundToDouble()
        ? '${cfg.gracePeriodSeconds.toInt()}'
        : cfg.gracePeriodSeconds.toStringAsFixed(2);
    _hasChanges = false;
  }

  Future<void> _loadInitialConfig() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    final cfg = await widget.controller.fetchLatestConfig();
    if (!mounted) return;
    if (cfg != null) {
      setState(() {
        _populateFields(cfg);
        _isLoading = false;
      });
    } else {
      setState(() {
        _loadError = widget.controller.configError ??
            'Could not load library configuration.';
        _isLoading = false;
      });
    }
  }

  void _recomputeDirty() {
    final init = _initialConfig;
    if (init == null) return;
    final nameChanged = _nameController.text.trim() != init.libraryName;
    final seatsChanged = int.tryParse(_seatsController.text.trim()) !=
        init.totalSeats;
    final graceVal = double.tryParse(_graceController.text.trim());
    final graceChanged = graceVal == null ||
        (graceVal - init.gracePeriodSeconds).abs() > 0.0001;
    final dirty = nameChanged || seatsChanged || graceChanged;
    if (dirty != _hasChanges && mounted) {
      setState(() => _hasChanges = dirty);
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    final newName = _nameController.text.trim();
    final totalSeats = int.parse(_seatsController.text.trim());
    final grace = double.parse(_graceController.text.trim());

    setState(() {
      _feedbackMessage = null;
      _feedbackIsError = false;
    });

    final error = await widget.controller.saveConfig(
      newLibraryName: newName,
      totalSeats: totalSeats,
      gracePeriodSeconds: grace,
    );

    if (!mounted) return;
    if (error == null) {
      final updated = widget.controller.config;
      if (updated != null) {
        _populateFields(updated);
      }
      setState(() {
        _feedbackMessage = 'Configuration saved and dashboard refreshed.';
        _feedbackIsError = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Library configuration updated successfully.'),
          backgroundColor: AppTheme.statusAvailable,
        ),
      );
    } else {
      setState(() {
        _feedbackMessage = error;
        _feedbackIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'Library Configuration',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            actions: [
              IconButton(
                tooltip: 'Reload configuration',
                onPressed: _isLoading || ctrl.isSavingConfig
                    ? null
                    : _loadInitialConfig,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.primary),
                )
              : _loadError != null && _initialConfig == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  size: 40,
                                  color: AppTheme.statusFull,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _loadError!,
                                  textAlign: TextAlign.center,
                                  style: textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _loadInitialConfig,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Form(
                                key: _formKey,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Reading Room Settings',
                                      style: textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Changes are saved to MySQL through the protected Flask API and immediately reflected in the Student Dashboard.',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: const Color(0xFF475569),
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                    TextFormField(
                                      controller: _nameController,
                                      textInputAction: TextInputAction.next,
                                      maxLength: 100,
                                      decoration: const InputDecoration(
                                        labelText: 'Library Name',
                                        hintText: 'Main Reading Room',
                                        prefixIcon:
                                            Icon(Icons.menu_book_outlined),
                                      ),
                                      validator: (value) {
                                        final trimmed = value?.trim() ?? '';
                                        if (trimmed.isEmpty) {
                                          return 'Library name cannot be empty.';
                                        }
                                        if (trimmed.length > 100) {
                                          return 'Library name cannot exceed 100 characters.';
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Note: If you rename the reading room permanently, also update LIBRARY_NAME in the server .env file.',
                                      style: textTheme.labelSmall?.copyWith(
                                        color: const Color(0xFF64748B),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    TextFormField(
                                      controller: _seatsController,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.next,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                      ],
                                      decoration: const InputDecoration(
                                        labelText: 'Total Seating Capacity',
                                        hintText: '200',
                                        prefixIcon:
                                            Icon(Icons.event_seat_outlined),
                                      ),
                                      validator: (value) {
                                        final parsed =
                                            int.tryParse(value?.trim() ?? '');
                                        if (parsed == null || parsed <= 0) {
                                          return 'Enter a whole number greater than 0.';
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 16),
                                    TextFormField(
                                      controller: _graceController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      textInputAction: TextInputAction.done,
                                      decoration: const InputDecoration(
                                        labelText: 'Grace Period (seconds)',
                                        hintText: '5.0',
                                        prefixIcon:
                                            Icon(Icons.timer_outlined),
                                      ),
                                      validator: (value) {
                                        final parsed = double.tryParse(
                                            value?.trim() ?? '');
                                        if (parsed == null ||
                                            !parsed.isFinite ||
                                            parsed < 0) {
                                          return 'Enter a non-negative number (e.g. 5 or 7.5).';
                                        }
                                        return null;
                                      },
                                    ),
                                    if (_feedbackMessage != null) ...[
                                      const SizedBox(height: 16),
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: (_feedbackIsError
                                                  ? AppTheme.statusFull
                                                  : AppTheme.statusAvailable)
                                              .withValues(alpha: 0.1),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Icon(
                                                  _feedbackIsError
                                                      ? Icons
                                                          .error_outline_rounded
                                                      : Icons
                                                          .check_circle_rounded,
                                                  size: 18,
                                                  color: _feedbackIsError
                                                      ? AppTheme.statusFull
                                                      : AppTheme
                                                          .statusAvailable,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    _feedbackMessage!,
                                                    style: textTheme.bodySmall
                                                        ?.copyWith(
                                                      color: _feedbackIsError
                                                          ? AppTheme.statusFull
                                                          : AppTheme
                                                              .statusAvailable,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (ctrl.keyRejected) ...[
                                              const SizedBox(height: 8),
                                              TextButton.icon(
                                                onPressed: () async {
                                                  await ctrl.signOut();
                                                  if (context.mounted) {
                                                    Navigator.of(context).pop();
                                                  }
                                                },
                                                icon: const Icon(
                                                  Icons.logout_rounded,
                                                  size: 16,
                                                ),
                                                label: const Text('Sign Out'),
                                                style: TextButton.styleFrom(
                                                  foregroundColor:
                                                      AppTheme.statusFull,
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 20),
                                    FilledButton.icon(
                                      onPressed:
                                          (!_hasChanges || ctrl.isSavingConfig)
                                              ? null
                                              : _save,
                                      icon: ctrl.isSavingConfig
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(Icons.save_outlined),
                                      label: Text(
                                        ctrl.isSavingConfig
                                            ? 'Saving...'
                                            : 'Save Changes',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
        );
      },
    );
  }
}
