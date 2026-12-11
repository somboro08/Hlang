import 'dart:async';

import 'package:flutter/material.dart';
import 'package:continuum_drafts/continuum_drafts.dart';

import '../core/auth/auth_session_controller.dart';
import '../core/theme/hlang_theme.dart';
import '../features/shell/hlang_shell.dart';

class HlangApp extends StatefulWidget {
  const HlangApp({
    required this.contributionDraft,
    required this.exploreDraft,
    required this.autosaveController,
    required this.authSession,
    super.key,
  });

  final DraftSession contributionDraft;
  final DraftSession exploreDraft;
  final DraftAutosaveController autosaveController;
  final AuthSessionController authSession;

  @override
  State<HlangApp> createState() => _HlangAppState();
}

class _HlangAppState extends State<HlangApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_checkpointSafely());
    }
  }

  Future<void> _checkpointSafely() async {
    try {
      await widget.autosaveController.checkpointNow();
    } catch (_) {
      // The draft remains dirty; the autosave controller can retry later.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.authSession.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Hlang',
        debugShowCheckedModeBanner: false,
        theme: HlangTheme.light,
        home: HlangShell(
          contributionDraft: widget.contributionDraft,
          exploreDraft: widget.exploreDraft,
          autosaveController: widget.autosaveController,
          authSession: widget.authSession,
        ),
      );
}
