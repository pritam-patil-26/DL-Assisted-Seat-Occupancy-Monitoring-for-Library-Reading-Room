import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../state/librarian_controller.dart';

/// Secure librarian sign-in view that verifies the `X-API-Key` against the
/// existing Flask backend before saving it in `flutter_secure_storage`.
class LibrarianLoginView extends StatefulWidget {
  const LibrarianLoginView({
    super.key,
    required this.controller,
  });

  final LibrarianController controller;

  @override
  State<LibrarianLoginView> createState() => _LibrarianLoginViewState();
}

class _LibrarianLoginViewState extends State<LibrarianLoginView> {
  final _formKey = GlobalKey<FormState>();
  final _keyController = TextEditingController();
  bool _obscureKey = true;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final ok = await widget.controller.signIn(_keyController.text);
    if (ok && mounted) {
      _keyController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.admin_panel_settings_rounded,
                              size: 32,
                              color: AppTheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Librarian Sign In',
                          textAlign: TextAlign.center,
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Enter the server API key (X-API-Key) to access configuration controls. It is verified with Flask before being saved securely on this device.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: const Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _keyController,
                          obscureText: _obscureKey,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) =>
                              ctrl.isAuthenticating ? null : _submit(),
                          decoration: InputDecoration(
                            labelText: 'API Key',
                            hintText: 'Enter librarian X-API-Key',
                            prefixIcon: const Icon(Icons.key_rounded),
                            suffixIcon: IconButton(
                              tooltip: _obscureKey ? 'Show key' : 'Hide key',
                              onPressed: () =>
                                  setState(() => _obscureKey = !_obscureKey),
                              icon: Icon(
                                _obscureKey
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'API key is required.';
                            }
                            return null;
                          },
                        ),
                        if (ctrl.authError != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color:
                                  AppTheme.statusFull.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color:
                                    AppTheme.statusFull.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  size: 18,
                                  color: AppTheme.statusFull,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    ctrl.authError!,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: AppTheme.statusFull,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: ctrl.isAuthenticating ? null : _submit,
                          icon: ctrl.isAuthenticating
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.verified_user_outlined),
                          label: Text(
                            ctrl.isAuthenticating
                                ? 'Verifying...'
                                : 'Verify & Sign In',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Server: ${ctrl.occupancyController.baseUrl}',
                          textAlign: TextAlign.center,
                          style: textTheme.labelSmall?.copyWith(
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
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
