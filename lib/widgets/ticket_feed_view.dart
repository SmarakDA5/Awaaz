import 'dart:async';
import 'package:flutter/material.dart';
import '../models/awaaz_models.dart';
import '../services/awaaz_service.dart';
import '../theme/awaaz_theme.dart';

class TicketFeedView extends StatefulWidget {
  const TicketFeedView({
    super.key,
    required this.clusters,
    required this.isLoading,
    required this.onRefresh,
    required this.onUpdateStatus,
    required this.onResidentFeedback,
    this.onNavigateToReport,
  });

  final List<IssueCluster> clusters;
  final bool isLoading;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String clusterId, String newStatus, String? note)
      onUpdateStatus;
  final Future<void> Function(String clusterId, bool isFixed) onResidentFeedback;
  final VoidCallback? onNavigateToReport;

  @override
  State<TicketFeedView> createState() => _TicketFeedViewState();
}

class _TicketFeedViewState extends State<TicketFeedView> {
  String _filter = 'All';
  final Set<String> _busyClusterIds = {};
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && widget.clusters.isNotEmpty) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  Future<void> _runClusterAction(
    String clusterId,
    Future<void> Function() action, {
    required String successMessage,
  }) async {
    if (_busyClusterIds.contains(clusterId)) return;
    setState(() => _busyClusterIds.add(clusterId));
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF12141B),
            content: Text(
              successMessage,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFFDC2626),
            content: Text(
              'Action failed: ${AwaazService.formatError(e)}',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busyClusterIds.remove(clusterId));
    }
  }

  Color _urgencyColor(String urgency) => switch (urgency) {
        'Critical' => const Color(0xFFEF4444),
        'High' => const Color(0xFFF97316),
        'Medium' => const Color(0xFFF59E0B),
        _ => const Color(0xFF10B981),
      };

  Color _statusColor(String status) => switch (status) {
        'Open' => const Color(0xFFF97316),
        'In Progress' => const Color(0xFF3B82F6),
        'Resolved' => const Color(0xFF14B8A6),
        'Verified Fixed' => const Color(0xFF10B981),
        _ => const Color(0xFF64748B),
      };

  String _relativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  String _emptyMessageForFilter() => switch (_filter) {
        'Open' => 'No open tickets right now.',
        'Resolved' => 'No closed tickets yet.',
        _ => 'No issues reported yet.',
      };

  Widget _buildMinimalStatsStrip(BuildContext context) {
    final colors = context.awaazColors;
    final total = widget.clusters.length;
    final openList = widget.clusters.where((c) => c.isOpen).toList();
    final urgentCount = openList
        .where((c) => c.urgency == 'Critical' || c.urgency == 'High')
        .length;
    final closedCount = total - openList.length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _StatColumn(
              label: 'Open',
              value: '${openList.length}',
              dotColor: const Color(0xFF6366F1),
            ),
          ),
          Container(width: 1, height: 28, color: colors.border),
          Expanded(
            child: _StatColumn(
              label: 'Urgent',
              value: '$urgentCount',
              dotColor: const Color(0xFFF97316),
            ),
          ),
          Container(width: 1, height: 28, color: colors.border),
          Expanded(
            child: _StatColumn(
              label: 'Closed',
              value: '$closedCount',
              dotColor: const Color(0xFF10B981),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final colors = context.awaazColors;
    const options = [
      ('All', 'All'),
      ('Open', 'Open'),
      ('Resolved', 'Closed'),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((entry) {
          final value = entry.$1;
          final label = entry.$2;
          final selected = _filter == value;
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
                  onTap: () => setState(() => _filter = value),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color:
                            selected ? colors.pillActiveFg : colors.inkSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTicketCard(BuildContext context, IssueCluster c) {
    final theme = Theme.of(context);
    final colors = context.awaazColors;
    final uColor = _urgencyColor(c.urgency);
    final sColor = _statusColor(c.status);
    final isBusy = _busyClusterIds.contains(c.id);
    final isReopened = c.status == 'Open';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Clean single metadata line
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                c.ticketCode,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.inkPrimary,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: uColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    c.urgency,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: uColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Text(
                '·  ${c.category}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.inkSecondary,
                ),
              ),
              if (c.reportCount > 1)
                Text(
                  '·  ${c.reportCount} reports',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.inkSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text(
                '·  ${_relativeTime(c.updatedAt)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.inkSecondary,
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          Text(
            c.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.inkPrimary,
              letterSpacing: -0.1,
            ),
          ),

          if (c.summary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              c.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.inkSecondary,
                height: 1.45,
              ),
            ),
          ],

          const SizedBox(height: 10),

          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 14,
                      color: colors.inkSecondary,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        c.locationTag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.inkPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                c.status,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: sColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),

          if (c.resolutionNote != null &&
              c.resolutionNote!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${isReopened ? 'Resident' : 'Update'}: ${c.resolutionNote}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.inkSecondary,
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (c.status == 'Open')
                OutlinedButton(
                  onPressed: isBusy
                      ? null
                      : () => _runClusterAction(
                            c.id,
                            () => widget.onUpdateStatus(
                              c.id,
                              'In Progress',
                              'Technician assigned',
                            ),
                            successMessage:
                                '${c.ticketCode} marked In Progress',
                          ),
                  child: const Text('Start Work'),
                ),
              if (c.status == 'Open' || c.status == 'In Progress')
                FilledButton.tonal(
                  onPressed: isBusy
                      ? null
                      : () => _runClusterAction(
                            c.id,
                            () => widget.onUpdateStatus(
                              c.id,
                              'Resolved',
                              'Issue fixed — awaiting confirmation',
                            ),
                            successMessage: '${c.ticketCode} marked Resolved',
                          ),
                  child: const Text('Mark Resolved'),
                ),
              if (c.status == 'Resolved') ...[
                FilledButton.icon(
                  onPressed: isBusy
                      ? null
                      : () => _runClusterAction(
                            c.id,
                            () => widget.onResidentFeedback(c.id, true),
                            successMessage: '${c.ticketCode} verified fixed',
                          ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Confirm Fixed'),
                ),
                OutlinedButton(
                  onPressed: isBusy
                      ? null
                      : () => _runClusterAction(
                            c.id,
                            () => widget.onResidentFeedback(c.id, false),
                            successMessage: '${c.ticketCode} reopened',
                          ),
                  child: const Text('Reopen'),
                ),
              ],
              if (c.status == 'Verified Fixed') ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.verified_rounded,
                        color: Color(0xFF10B981),
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'Verified (${c.residentConfirmations})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: const Color(0xFF10B981),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: isBusy
                      ? null
                      : () => _runClusterAction(
                            c.id,
                            () => widget.onResidentFeedback(c.id, false),
                            successMessage: '${c.ticketCode} reopened',
                          ),
                  child: const Text('Reopen'),
                ),
              ],
              if (isBusy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.awaazColors;
    final filtered = widget.clusters.where((c) {
      if (_filter == 'Open') return c.isOpen;
      if (_filter == 'Resolved') return !c.isOpen;
      return true;
    }).toList();

    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.surfaceSubtle,
      onRefresh: widget.onRefresh,
      child: CustomScrollView(
        primary: false,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildMinimalStatsStrip(context),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    Text(
                      'Tickets (${filtered.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.inkPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: _buildFilterBar(context),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
          if (widget.isLoading && filtered.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (filtered.isEmpty)
            SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 36,
                ),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.inbox_outlined,
                      size: 28,
                      color: colors.inkSecondary.withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _emptyMessageForFilter(),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.inkSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (widget.onNavigateToReport != null &&
                        widget.clusters.isEmpty) ...[
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: widget.onNavigateToReport,
                        icon: const Icon(Icons.mic_none_rounded, size: 17),
                        label: const Text('Report an issue'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 32),
              sliver: SliverList.separated(
                itemCount: filtered.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) =>
                    _buildTicketCard(context, filtered[index]),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({
    required this.label,
    required this.value,
    required this.dotColor,
  });

  final String label;
  final String value;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.awaazColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: colors.inkPrimary,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.inkSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
