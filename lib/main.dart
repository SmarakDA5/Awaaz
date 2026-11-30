import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/awaaz_config.dart';
import 'services/awaaz_service.dart';
import 'theme/awaaz_theme.dart';
import 'widgets/flow_capture_card.dart';
import 'widgets/ticket_feed_view.dart';

const String _prefAccessCode = 'awaaz_section_access_code';
const String _prefSectionName = 'awaaz_section_name';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final supabaseUrl = AwaazConfig.supabaseUrl;
  final supabasePublishableKey = AwaazConfig.supabasePublishableKey;

  bool supabaseReady = false;
  String? configNotice;

  final validationError =
      AwaazConfig.validateCredentials(supabaseUrl, supabasePublishableKey);
  if (validationError != null) {
    configNotice = validationError;
  } else {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabasePublishableKey,
      );
      supabaseReady = true;
    } catch (e) {
      configNotice = 'Supabase init failed: $e';
    }
  }

  String? savedCode;
  String? savedSectionName;
  try {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefAccessCode) ?? '';
    if (AwaazService.isValidAccessCodeFormat(stored)) {
      savedCode = AwaazService.normalizeAccessCode(stored);
      savedSectionName = prefs.getString(_prefSectionName);
    }
  } catch (_) {
    // Ignore storage read failures on boot
  }

  runApp(
    AwaazApp(
      supabaseEnabled: supabaseReady,
      initialAccessCode: savedCode,
      initialSectionName: savedSectionName,
      configNotice: configNotice,
    ),
  );
}

enum _AwaazPanel { report, tickets }

class AwaazApp extends StatefulWidget {
  const AwaazApp({
    super.key,
    required this.supabaseEnabled,
    this.initialAccessCode,
    this.initialSectionName,
    this.configNotice,
    this.initialThemeMode = ThemeMode.system,
  });

  final bool supabaseEnabled;
  final String? initialAccessCode;
  final String? initialSectionName;
  final String? configNotice;
  final ThemeMode initialThemeMode;

  @override
  State<AwaazApp> createState() => _AwaazAppState();
}

class _AwaazAppState extends State<AwaazApp> {
  late ThemeMode _themeMode;
  String? _accessCode;
  String? _sectionName;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialThemeMode;
    _accessCode = widget.initialAccessCode;
    _sectionName = widget.initialSectionName;
  }

  void _toggleTheme(Brightness currentBrightness) {
    setState(() {
      _themeMode = currentBrightness == Brightness.dark
          ? ThemeMode.light
          : ThemeMode.dark;
    });
  }

  Future<String?> _enterSection(String rawCode) async {
    final code = AwaazService.normalizeAccessCode(rawCode);
    if (!AwaazService.isValidAccessCodeFormat(code)) {
      return 'Enter a 6-character key (letters and numbers).';
    }

    String resolvedName = 'Local · $code';
    if (widget.supabaseEnabled) {
      try {
        final info = await AwaazService.verifyAccessCode(code);
        resolvedName = info.name;
      } catch (e) {
        return AwaazService.formatError(e);
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefAccessCode, code);
      await prefs.setString(_prefSectionName, resolvedName);
    } catch (_) {}

    if (mounted) {
      setState(() {
        _accessCode = code;
        _sectionName = resolvedName;
      });
    }
    return null;
  }

  Future<void> _leaveSection() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefAccessCode);
      await prefs.remove(_prefSectionName);
    } catch (_) {}

    if (mounted) {
      setState(() {
        _accessCode = null;
        _sectionName = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCode = _accessCode;
    return MaterialApp(
      title: 'Awaaz',
      debugShowCheckedModeBanner: false,
      theme: AwaazTheme.light(),
      darkTheme: AwaazTheme.dark(),
      themeMode: _themeMode,
      home: activeCode == null
          ? _SectionAccessScreen(
              supabaseEnabled: widget.supabaseEnabled,
              configNotice: widget.configNotice,
              onSubmitCode: _enterSection,
              onToggleTheme: _toggleTheme,
            )
          : AwaazHomeScreen(
              key: ValueKey(activeCode),
              supabaseEnabled: widget.supabaseEnabled,
              accessCode: activeCode,
              initialSectionName: _sectionName,
              configNotice: widget.configNotice,
              onToggleTheme: _toggleTheme,
              onSwitchSection: _leaveSection,
            ),
    );
  }
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

class _SectionAccessScreen extends StatefulWidget {
  const _SectionAccessScreen({
    required this.supabaseEnabled,
    required this.onSubmitCode,
    required this.onToggleTheme,
    this.configNotice,
  });

  final bool supabaseEnabled;
  final Future<String?> Function(String code) onSubmitCode;
  final void Function(Brightness currentBrightness) onToggleTheme;
  final String? configNotice;

  @override
  State<_SectionAccessScreen> createState() => _SectionAccessScreenState();
}

class _SectionAccessScreenState extends State<_SectionAccessScreen> {
  final TextEditingController _codeController = TextEditingController();
  bool _isChecking = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isChecking) return;
    setState(() {
      _isChecking = true;
      _error = null;
    });
    final err = await widget.onSubmitCode(_codeController.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isChecking = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.awaazColors;
    final isDark = theme.brightness == Brightness.dark;
    final codeLen = _codeController.text.trim().length;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 62,
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.campaign_rounded,
                color: Colors.white,
                size: 17,
              ),
            ),
            const SizedBox(width: 9),
            Text(
              'Awaaz',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: colors.inkPrimary,
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: _CircleHeaderButton(
              tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
              onPressed: () => widget.onToggleTheme(theme.brightness),
              child: Icon(
                isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                size: 18,
                color: colors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: colors.border),
                      boxShadow: [
                        BoxShadow(
                          color: colors.cardShadow,
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Enter section key',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.inkPrimary,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Enter the 6-character key for your society block or ward. Enter the key "T3ST3R" for testing purposes',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.inkSecondary,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _codeController,
                          autofocus: true,
                          enabled: !_isChecking,
                          textAlign: TextAlign.center,
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => setState(() => _error = null),
                          onSubmitted: (_) => _submit(),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[A-Za-z0-9]'),
                            ),
                            LengthLimitingTextInputFormatter(6),
                            _UpperCaseTextFormatter(),
                          ],
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 6,
                            color: colors.inkPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'K7P9M2',
                            hintStyle: TextStyle(
                              fontSize: 20,
                              letterSpacing: 6,
                              color: colors.inkSecondary.withValues(alpha: 0.4),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFEF4444),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton(
                          onPressed:
                              (_isChecking || codeLen < 6) ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.pillActiveBg,
                            foregroundColor: colors.pillActiveFg,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: _isChecking
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Continue'),
                        ),
                      ],
                    ),
                  ),
                  if (!widget.supabaseEnabled &&
                      widget.configNotice != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.border),
                      ),
                      child: Text(
                        'Offline mode: ${widget.configNotice}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.inkSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AwaazHomeScreen extends StatefulWidget {
  const AwaazHomeScreen({
    super.key,
    required this.supabaseEnabled,
    required this.accessCode,
    this.initialSectionName,
    this.configNotice,
    this.onToggleTheme,
    this.onSwitchSection,
  });

  final bool supabaseEnabled;
  final String accessCode;
  final String? initialSectionName;
  final String? configNotice;
  final void Function(Brightness currentBrightness)? onToggleTheme;
  final Future<void> Function()? onSwitchSection;

  @override
  State<AwaazHomeScreen> createState() => _AwaazHomeScreenState();
}

class _AwaazHomeScreenState extends State<AwaazHomeScreen>
    with WidgetsBindingObserver {
  final GlobalKey _captureKey = GlobalKey();
  final GlobalKey _feedKey = GlobalKey();

  late final AwaazService _service;
  _AwaazPanel _activePanel = _AwaazPanel.report;
  int _focusTick = 0;
  bool _isSyncing = false;
  Future<void>? _inFlightRefresh;
  String? _bannerNotice;
  DateTime? _lastResumeRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bannerNotice = widget.configNotice;
    _service = AwaazService(
      supabaseEnabled: widget.supabaseEnabled,
      accessCode: widget.accessCode,
      initialSectionName: widget.initialSectionName,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted && _activePanel == _AwaazPanel.report) {
        setState(() => _focusTick++);
      }

      if (widget.supabaseEnabled && !_service.accessRevoked) {
        final now = DateTime.now();
        if (_lastResumeRefresh == null ||
            now.difference(_lastResumeRefresh!) >= const Duration(seconds: 5)) {
          _lastResumeRefresh = now;
          unawaited(_triggerRefresh());
        }
      }
    }
  }

  Future<void> _triggerRefresh() {
    if (!mounted) return Future<void>.value();
    final existing = _inFlightRefresh;
    if (existing != null) return existing;

    setState(() => _isSyncing = true);
    final future = _service.refresh().whenComplete(() {
      _inFlightRefresh = null;
      if (mounted) setState(() => _isSyncing = false);
    });
    _inFlightRefresh = future;
    return future;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _service.dispose();
    super.dispose();
  }

  Future<bool> _handleComplaintSubmit(
      String rawText, String residentUnit) async {
    try {
      final outcome = await _service.submitComplaint(
        rawDictatedText: rawText,
        residentUnit: residentUnit,
      );

      if (!mounted) return true;
      final code = outcome.cluster.ticketCode;
      final message = outcome.wasDeduplicated
          ? '$code updated (${outcome.cluster.reportCount} reports)'
          : '$code logged — ${outcome.triage.title}';

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF12141B),
            action: SnackBarAction(
              label: 'View',
              textColor: const Color(0xFFFB923C),
              onPressed: () {
                if (mounted) {
                  setState(() => _activePanel = _AwaazPanel.tickets);
                }
              },
            ),
            content: Row(
              children: [
                const Icon(
                  Icons.check_circle,
                  color: Color(0xFF22C55E),
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        );
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 4),
              behavior: SnackBarBehavior.floating,
              backgroundColor: const Color(0xFFDC2626),
              content: Text(
                'Could not log complaint: ${AwaazService.formatError(e)}',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          );
      }
      return false;
    }
  }

  Widget _buildPanelSwitcher(BuildContext context, int openCount, bool compact) {
    final colors = context.awaazColors;

    if (compact) {
      return PopupMenuButton<_AwaazPanel>(
        tooltip: 'Switch panel',
        initialValue: _activePanel,
        onSelected: (panel) => setState(() => _activePanel = panel),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: _AwaazPanel.report,
            child: Row(
              children: [
                Icon(
                  Icons.mic_none_rounded,
                  size: 18,
                  color: _activePanel == _AwaazPanel.report
                      ? colors.accent
                      : colors.inkSecondary,
                ),
                const SizedBox(width: 10),
                const Text('Report'),
              ],
            ),
          ),
          PopupMenuItem(
            value: _AwaazPanel.tickets,
            child: Row(
              children: [
                Icon(
                  Icons.receipt_long_outlined,
                  size: 18,
                  color: _activePanel == _AwaazPanel.tickets
                      ? colors.accent
                      : colors.inkSecondary,
                ),
                const SizedBox(width: 10),
                Text(openCount > 0 ? 'Tickets ($openCount)' : 'Tickets'),
              ],
            ),
          ),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _activePanel == _AwaazPanel.report
                    ? 'Report'
                    : openCount > 0
                        ? 'Tickets ($openCount)'
                        : 'Tickets',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.inkPrimary,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.inkSecondary,
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PanelTabPill(
            label: 'Report',
            selected: _activePanel == _AwaazPanel.report,
            onTap: () => setState(() => _activePanel = _AwaazPanel.report),
          ),
          _PanelTabPill(
            label: openCount > 0 ? 'Tickets ($openCount)' : 'Tickets',
            selected: _activePanel == _AwaazPanel.tickets,
            onTap: () => setState(() => _activePanel = _AwaazPanel.tickets),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.awaazColors;
    final isDark = theme.brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final width = MediaQuery.sizeOf(context).width;
        final isCompactHeader = width < 540;
        final openCount = _service.clusters.where((c) => c.isOpen).length;
        final activeError = _service.lastError ?? _bannerNotice;

        final captureWidget = FlowCaptureCard(
          key: _captureKey,
          onSubmit: _handleComplaintSubmit,
          onTranscribeAudio: widget.supabaseEnabled
              ? (wavBytes) => _service.transcribeAudio(wavBytes: wavBytes)
              : null,
          isActiveView: _activePanel == _AwaazPanel.report,
          focusTick: _focusTick,
        );

        final feedWidget = TicketFeedView(
          key: _feedKey,
          clusters: _service.clusters,
          isLoading: _service.isLoading,
          onRefresh: _triggerRefresh,
          onUpdateStatus: (id, status, note) => _service.updateStatus(
            clusterId: id,
            newStatus: status,
            resolutionNote: note,
          ),
          onResidentFeedback: (id, fixed) => _service.submitResidentFeedback(
            clusterId: id,
            isFixed: fixed,
          ),
          onNavigateToReport: () =>
              setState(() => _activePanel = _AwaazPanel.report),
        );

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            toolbarHeight: 62,
            title: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: colors.accent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    Icons.campaign_rounded,
                    color: Colors.white,
                    size: 17,
                  ),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Awaaz',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: colors.inkPrimary,
                          letterSpacing: -0.3,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        _service.sectionName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.inkSecondary,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _buildPanelSwitcher(context, openCount, isCompactHeader),
              ],
            ),
            actions: [
              if (widget.supabaseEnabled)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _CircleHeaderButton(
                    tooltip: 'Sync tickets',
                    onPressed: _isSyncing ? null : _triggerRefresh,
                    child: _isSyncing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.sync_rounded,
                            size: 18,
                            color: colors.inkPrimary,
                          ),
                  ),
                ),
              if (widget.onSwitchSection != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _CircleHeaderButton(
                    tooltip: 'Switch section key (${widget.accessCode})',
                    onPressed: widget.onSwitchSection,
                    child: Icon(
                      Icons.key_rounded,
                      size: 17,
                      color: colors.inkPrimary,
                    ),
                  ),
                ),
              if (widget.onToggleTheme != null)
                Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: _CircleHeaderButton(
                    tooltip: isDark
                        ? 'Switch to light mode'
                        : 'Switch to dark mode',
                    onPressed: () => widget.onToggleTheme!(theme.brightness),
                    child: Icon(
                      isDark
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      size: 18,
                      color: colors.inkPrimary,
                    ),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  children: [
                    if (activeError != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2D1215)
                              : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF7F1D1D)
                                : const Color(0xFFFECACA),
                          ),
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            return Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: constraints.maxWidth,
                                  ),
                                  child: Text(
                                    activeError,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFFFCA5A5)
                                          : const Color(0xFF991B1B),
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_service.accessRevoked &&
                                        widget.onSwitchSection != null)
                                      TextButton(
                                        onPressed: widget.onSwitchSection,
                                        child: const Text('Change Key'),
                                      )
                                    else if (widget.supabaseEnabled)
                                      TextButton(
                                        onPressed:
                                            _isSyncing ? null : _triggerRefresh,
                                        child: const Text('Retry'),
                                      ),
                                    TextButton(
                                      onPressed: () {
                                        _service.clearError();
                                        setState(() => _bannerNotice = null);
                                      },
                                      child: const Text('Dismiss'),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    Expanded(
                      child: IndexedStack(
                        index: _activePanel.index,
                        children: [
                          SingleChildScrollView(
                            primary: false,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
                            child: captureWidget,
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                            child: feedWidget,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PanelTabPill extends StatelessWidget {
  const _PanelTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.awaazColors;
    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: selected ? colors.pillActiveBg : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? colors.pillActiveFg : colors.inkSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleHeaderButton extends StatelessWidget {
  const _CircleHeaderButton({
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.awaazColors;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surface,
        shape: CircleBorder(side: BorderSide(color: colors.border)),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
