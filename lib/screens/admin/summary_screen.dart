import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

enum SummaryRange { last7Days, last30Days, allTime }

typedef AdminSummaryLoader =
    Future<AdminSummaryData> Function(SummaryRange range);

class AdminSummaryTopic {
  const AdminSummaryTopic({required this.title, required this.count});

  final String title;
  final int count;
}

class AdminSummaryFeedback {
  const AdminSummaryFeedback({required this.question, required this.answer});

  final String question;
  final String answer;
}

class AdminSummaryData {
  const AdminSummaryData({
    required this.campusQuestions,
    required this.unansweredQuestions,
    required this.helpfulRatings,
    required this.notHelpfulRatings,
    required this.topics,
    required this.notHelpfulAnswers,
  });

  final int campusQuestions;
  final int unansweredQuestions;
  final int helpfulRatings;
  final int notHelpfulRatings;
  final List<AdminSummaryTopic> topics;
  final List<AdminSummaryFeedback> notHelpfulAnswers;

  bool get isEmpty =>
      campusQuestions == 0 &&
      unansweredQuestions == 0 &&
      helpfulRatings == 0 &&
      notHelpfulRatings == 0 &&
      topics.isEmpty &&
      notHelpfulAnswers.isEmpty;
}

/// Admin-only summary prototype. The default loader uses labeled sample data;
/// replace it with the agreed backend contract when Naval confirms its fields.
class AdminSummaryScreen extends StatefulWidget {
  const AdminSummaryScreen({super.key, this.loadSummary});

  final AdminSummaryLoader? loadSummary;

  @override
  State<AdminSummaryScreen> createState() => _AdminSummaryScreenState();
}

class _AdminSummaryScreenState extends State<AdminSummaryScreen> {
  SummaryRange _range = SummaryRange.last7Days;
  late Future<AdminSummaryData> _summary;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _summary = widget.loadSummary?.call(_range) ?? _sampleSummary(_range);
  }

  void _changeRange(SummaryRange range) {
    setState(() {
      _range = range;
      _load();
    });
  }

  static Future<AdminSummaryData> _sampleSummary(SummaryRange range) async {
    final multiplier = switch (range) {
      SummaryRange.last7Days => 1,
      SummaryRange.last30Days => 4,
      SummaryRange.allTime => 12,
    };
    return AdminSummaryData(
      campusQuestions: 48 * multiplier,
      unansweredQuestions: 7 * multiplier,
      helpfulRatings: 31 * multiplier,
      notHelpfulRatings: 4 * multiplier,
      topics: [
        AdminSummaryTopic(title: 'Enrollment', count: 18 * multiplier),
        AdminSummaryTopic(title: 'Campus directions', count: 12 * multiplier),
        AdminSummaryTopic(title: 'Registrar requests', count: 9 * multiplier),
      ],
      notHelpfulAnswers: const [
        AdminSummaryFeedback(
          question: 'Can I submit Form 137 after enrollment?',
          answer: 'Please confirm the accepted deadline with the Registrar.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Summary')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        const Text(
          'Campus activity and answer feedback',
          style: TextStyle(color: AppColors.inkMuted),
        ),
        const SizedBox(height: 16),
        SegmentedButton<SummaryRange>(
          segments: const [
            ButtonSegment(value: SummaryRange.last7Days, label: Text('7 days')),
            ButtonSegment(
              value: SummaryRange.last30Days,
              label: Text('30 days'),
            ),
            ButtonSegment(value: SummaryRange.allTime, label: Text('All time')),
          ],
          selected: {_range},
          onSelectionChanged: (selection) => _changeRange(selection.first),
        ),
        const SizedBox(height: 12),
        const _SampleDataNotice(),
        const SizedBox(height: 16),
        FutureBuilder<AdminSummaryData>(
          future: _summary,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const _SummaryState(
                message: 'Loading summary…',
                child: CircularProgressIndicator(),
              );
            }
            if (snapshot.hasError) {
              return _SummaryState(
                icon: Icons.cloud_off_outlined,
                message: 'Could not load the summary.',
                child: TextButton.icon(
                  onPressed: () => setState(_load),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              );
            }
            final data = snapshot.data;
            if (data == null || data.isEmpty) {
              return const _SummaryState(
                icon: Icons.insights_outlined,
                message: 'No data yet',
              );
            }
            return _SummaryContent(data: data);
          },
        ),
      ],
    ),
  );
}

class _SummaryContent extends StatelessWidget {
  const _SummaryContent({required this.data});

  final AdminSummaryData data;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _MetricCard(
            label: 'Campus questions',
            value: data.campusQuestions,
            icon: Icons.forum_outlined,
            tint: AppColors.waterTint,
          ),
          _MetricCard(
            label: 'Unanswered',
            value: data.unansweredQuestions,
            icon: Icons.help_outline,
            tint: AppColors.sandSoft,
          ),
        ],
      ),
      const SizedBox(height: 20),
      const _SectionTitle('Most asked topics'),
      const SizedBox(height: 8),
      if (data.topics.isEmpty)
        const Text(
          'No topic data yet.',
          style: TextStyle(color: AppColors.inkMuted),
        )
      else
        Card(
          elevation: 0,
          color: AppColors.white,
          child: Column(
            children: [
              for (var i = 0; i < data.topics.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.waterTint,
                    foregroundColor: AppColors.waterDeep,
                    child: Text('${i + 1}'),
                  ),
                  title: Text(data.topics[i].title),
                  trailing: Text('${data.topics[i].count}'),
                ),
              ],
            ],
          ),
        ),
      const SizedBox(height: 20),
      const _SectionTitle('Answer feedback'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _MetricCard(
            label: 'Helpful',
            value: data.helpfulRatings,
            icon: Icons.thumb_up_alt_outlined,
            tint: AppColors.waterTint,
          ),
          _MetricCard(
            label: 'Not helpful',
            value: data.notHelpfulRatings,
            icon: Icons.thumb_down_alt_outlined,
            tint: AppColors.sandSoft,
          ),
        ],
      ),
      const SizedBox(height: 16),
      const _SectionTitle('Answers marked Not helpful'),
      const SizedBox(height: 8),
      if (data.notHelpfulAnswers.isEmpty)
        const Text(
          'No answers need review.',
          style: TextStyle(color: AppColors.inkMuted),
        )
      else
        for (final feedback in data.notHelpfulAnswers)
          Card(
            elevation: 0,
            color: AppColors.white,
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Question',
                    style: TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(feedback.question),
                  const SizedBox(height: 12),
                  const Text(
                    'Answer',
                    style: TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(feedback.answer),
                ],
              ),
            ),
          ),
    ],
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.tint,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: (MediaQuery.sizeOf(context).width - 52) / 2,
    child: Card(
      elevation: 0,
      color: tint,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.earthDeep),
            const SizedBox(height: 12),
            Text(
              '$value',
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(label, style: const TextStyle(color: AppColors.inkMuted)),
          ],
        ),
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: const TextStyle(
      color: AppColors.ink,
      fontSize: 17,
      fontWeight: FontWeight.w700,
    ),
  );
}

class _SampleDataNotice extends StatelessWidget {
  const _SampleDataNotice();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.neutralTint,
      borderRadius: BorderRadius.circular(14),
    ),
    child: const Row(
      children: [
        Icon(Icons.science_outlined, size: 18, color: AppColors.earthDeep),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'Sample data for layout review. Not live campus statistics.',
            style: TextStyle(color: AppColors.inkMuted, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class _SummaryState extends StatelessWidget {
  const _SummaryState({required this.message, this.icon, this.child});

  final String message;
  final IconData? icon;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        if (icon != null) Icon(icon, size: 36, color: AppColors.inkMuted),
        if (icon != null) const SizedBox(height: 10),
        Text(message, textAlign: TextAlign.center),
        if (child != null) ...[const SizedBox(height: 8), child!],
      ],
    ),
  );
}
