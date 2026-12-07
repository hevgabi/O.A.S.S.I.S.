import 'package:flutter/material.dart';

import '../../models/interaction_log.dart';
import '../../models/unanswered_inquiry.dart';
import '../../services/admin_service.dart';
import '../../theme/app_colors.dart';
import 'log_details_screen.dart';

/// What Students and Visitors ask about, one card per topic.
class InteractionLogsScreen extends StatefulWidget {
  const InteractionLogsScreen({super.key, this.refresh = 0});

  /// The list reloads when this changes.
  final int refresh;

  @override
  State<InteractionLogsScreen> createState() => _InteractionLogsScreenState();
}

class _InteractionLogsScreenState extends State<InteractionLogsScreen> {
  final _search = TextEditingController();
  InquirySourceType? _source;
  bool _unanswered = false;
  DateTimeRange? _dates;

  List<InteractionLog> _logs = [];
  bool _loading = true;
  bool _hasMore = false;
  Object? _error;

  // Only the newest request may change the list.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _buildNewLogs();
  }

  @override
  void didUpdateWidget(InteractionLogsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refresh != oldWidget.refresh) {
      _load();
      _buildNewLogs();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _buildNewLogs() async {
    try {
      final built = await AdminService.instance.buildLogs();
      if (built > 0 && mounted) await _load();
    } catch (error) {
      // The questions are still listed one by one until the next try.
      debugPrint('build-logs failed: $error');
    }
  }

  Future<void> _load({bool more = false}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      if (!more) _hasMore = false;
    });
    try {
      final page = await AdminService.instance.searchLogs(
        search: _search.text,
        source: _source,
        unanswered: _unanswered,
        dates: _dates,
        after: more ? _logs.last : null,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _logs = more ? [..._logs, ...page] : page;
        _hasMore = page.length == AdminService.logPageSize;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        if (!more) _logs = [];
        _error = error;
        _loading = false;
      });
    }
  }

  void _filter(VoidCallback change) {
    change();
    _load();
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2026),
      lastDate: now,
      initialDateRange: _dates,
    );
    if (picked != null && mounted) _filter(() => _dates = picked);
  }

  bool get _isFiltered =>
      _search.text.trim().isNotEmpty ||
      _source != null ||
      _unanswered ||
      _dates != null;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          sliver: SliverList.list(
            children: [
              TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                onSubmitted: (_) => _load(),
                decoration: InputDecoration(
                  hintText: 'Search topic, student ID, or email',
                  suffixIcon: IconButton(
                    tooltip: 'Search',
                    onPressed: _load,
                    icon: const Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _filters(),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: _logs.length,
            itemBuilder: (context, index) => _logCard(_logs[index]),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverToBoxAdapter(child: _listEnd()),
        ),
      ],
    );
  }

  Widget _filters() {
    final words = MaterialLocalizations.of(context);
    final dates = _dates;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        _chip(
          'Students',
          _source == InquirySourceType.student,
          (on) => _source = on ? InquirySourceType.student : null,
        ),
        _chip(
          'Visitors',
          _source == InquirySourceType.visitor,
          (on) => _source = on ? InquirySourceType.visitor : null,
        ),
        _chip('Unanswered', _unanswered, (on) => _unanswered = on),
        InputChip(
          label: Text(
            dates == null
                ? 'Any date'
                : '${words.formatShortMonthDay(dates.start)} to '
                      '${words.formatShortMonthDay(dates.end)}',
          ),
          avatar: const Icon(
            Icons.calendar_today_outlined,
            size: 16,
            color: AppColors.inkMuted,
          ),
          backgroundColor: AppColors.white,
          selectedColor: AppColors.waterTint,
          showCheckmark: false,
          selected: dates != null,
          onPressed: _pickDates,
          onDeleted: dates == null ? null : () => _filter(() => _dates = null),
          deleteButtonTooltipMessage: 'Clear dates',
        ),
      ],
    );
  }

  Widget _chip(String label, bool selected, ValueChanged<bool> onChanged) =>
      FilterChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        backgroundColor: AppColors.white,
        selectedColor: AppColors.waterTint,
        onSelected: (on) => _filter(() => onChanged(on)),
      );

  Widget _logCard(InteractionLog log) {
    final count = log.questionCount;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => LogDetailsScreen(log: log)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                log.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (log.summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  log.summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, height: 1.4),
                ),
              ],
              const SizedBox(height: 10),
              Text(log.who, style: _muted),
              const SizedBox(height: 2),
              Text(formatLogTime(context, log), style: _muted),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(
                  text: count == 1 ? '1 question' : '$count questions',
                  children: [
                    if (log.unansweredCount > 0)
                      TextSpan(
                        text: ' · ${log.unansweredCount} unanswered',
                        style: const TextStyle(
                          color: AppColors.earth,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                style: _muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _muted = TextStyle(color: AppColors.inkMuted, fontSize: 13);

  /// What comes after the cards: progress, an error, or the next page.
  Widget _listEnd() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error case final error?) {
      return Column(
        children: [
          Text(
            'Could not load the logs. ${adminErrorHint(error)}',
            textAlign: TextAlign.center,
          ),
          TextButton(
            onPressed: () => _load(more: _logs.isNotEmpty),
            child: const Text('Retry'),
          ),
        ],
      );
    }
    if (_logs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          _isFiltered ? 'No log matches this search.' : 'No logs yet.',
          textAlign: TextAlign.center,
        ),
      );
    }
    if (_hasMore) {
      return TextButton(
        onPressed: () => _load(more: true),
        child: const Text('Load more'),
      );
    }
    return const Text(
      'Personal messages are not logged. Visitors stay anonymous.',
      textAlign: TextAlign.center,
      style: _muted,
    );
  }
}
