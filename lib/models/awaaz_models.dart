String _nonEmptyString(dynamic value, String fallback) {
  final str = value?.toString().replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  return str.isEmpty ? fallback : str;
}

int _nonNegativeInt(dynamic value, int fallback) {
  final parsed = value is num
      ? value.toInt()
      : int.tryParse(value?.toString().trim() ?? '');
  if (parsed == null) return fallback;
  return parsed < 0 ? 0 : parsed;
}

class TriageResult {
  const TriageResult({
    required this.detectedLanguage,
    required this.englishTranslation,
    required this.title,
    required this.summary,
    required this.category,
    required this.locationTag,
    required this.urgency,
    required this.urgencyReason,
    required this.matchedClusterId,
    required this.matchConfidence,
  });

  static const Set<String> _placeholders = {
    'null',
    'undefined',
    'none',
    'n/a',
    'na',
  };

  final String detectedLanguage;
  final String englishTranslation;
  final String title;
  final String summary;
  final String category;
  final String locationTag;
  final String urgency;
  final String urgencyReason;
  final String? matchedClusterId;
  final double matchConfidence;

  factory TriageResult.fromJson(Map<String, dynamic> json) {
    final rawMatch = json['matched_cluster_id']?.toString().trim() ?? '';
    final matchedId =
        (rawMatch.isNotEmpty && !_placeholders.contains(rawMatch.toLowerCase()))
            ? rawMatch
            : null;

    final rawConf = json['match_confidence'];
    double parsedConf;
    if (rawConf is num) {
      parsedConf = rawConf.toDouble();
    } else {
      final match = RegExp(r'-?(?:\d+(?:\.\d+)?|\.\d+)')
          .firstMatch((rawConf?.toString() ?? '').trim());
      parsedConf =
          match == null ? 0.0 : (double.tryParse(match.group(0)!) ?? 0.0);
    }
    if (!parsedConf.isFinite || parsedConf < 0.0 || parsedConf > 100.0) {
      parsedConf = 0.0;
    } else if (parsedConf > 1.0) {
      parsedConf = parsedConf / 100.0;
    }

    final title = _nonEmptyString(json['title'], 'Community issue reported');
    final translation = (json['english_translation'] ?? '').toString().trim();
    final rawSummary = (json['summary'] ?? '')
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return TriageResult(
      detectedLanguage: _nonEmptyString(json['detected_language'], 'Other'),
      englishTranslation: translation,
      title: title,
      summary: rawSummary.isNotEmpty
          ? rawSummary
          : (translation.isNotEmpty ? translation : title),
      category: _nonEmptyString(json['category'], 'Other'),
      locationTag: _nonEmptyString(json['location_tag'], 'General'),
      urgency: _nonEmptyString(json['urgency'], 'Medium'),
      urgencyReason: (json['urgency_reason'] ?? '')
          .toString()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
      matchedClusterId: matchedId,
      matchConfidence: parsedConf.clamp(0.0, 1.0),
    );
  }
}

class IssueCluster {
  const IssueCluster({
    required this.id,
    required this.ticketCode,
    required this.title,
    required this.summary,
    required this.category,
    required this.locationTag,
    required this.urgency,
    required this.urgencyReason,
    required this.status,
    required this.reportCount,
    required this.residentConfirmations,
    required this.createdAt,
    required this.updatedAt,
    this.resolutionNote,
  });

  final String id;
  final String ticketCode;
  final String title;
  final String summary;
  final String category;
  final String locationTag;
  final String urgency;
  final String urgencyReason;
  final String status;
  final String? resolutionNote;
  final int reportCount;
  final int residentConfirmations;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isOpen => status == 'Open' || status == 'In Progress';

  Map<String, dynamic> toTriageSummaryJson() => {
        'id': id,
        'ticket_code': ticketCode,
        'title': title,
        'summary': summary,
        'category': category,
        'location_tag': locationTag,
      };

  factory IssueCluster.fromJson(Map<String, dynamic> json) {
    final rawId = json['id']?.toString().trim() ?? '';
    if (rawId.isEmpty) {
      throw const FormatException('IssueCluster JSON missing id');
    }

    final rawNote = json['resolution_note']
        ?.toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return IssueCluster(
      id: rawId,
      ticketCode: _nonEmptyString(json['ticket_code'], 'AWZ-000'),
      title: _nonEmptyString(json['title'], 'Community issue reported'),
      summary: (json['summary'] ?? '')
          .toString()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
      category: _nonEmptyString(json['category'], 'Other'),
      locationTag: _nonEmptyString(json['location_tag'], 'General'),
      urgency: _nonEmptyString(json['urgency'], 'Medium'),
      urgencyReason: (json['urgency_reason'] ?? '')
          .toString()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
      status: _nonEmptyString(json['status'], 'Open'),
      resolutionNote: (rawNote != null && rawNote.isNotEmpty) ? rawNote : null,
      reportCount: _nonNegativeInt(json['report_count'], 1),
      residentConfirmations: _nonNegativeInt(json['resident_confirmations'], 0),
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updated_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }

  IssueCluster copyWith({
    String? status,
    String? urgency,
    String? urgencyReason,
    String? resolutionNote,
    int? reportCount,
    int? residentConfirmations,
    DateTime? updatedAt,
  }) {
    return IssueCluster(
      id: id,
      ticketCode: ticketCode,
      title: title,
      summary: summary,
      category: category,
      locationTag: locationTag,
      urgency: urgency ?? this.urgency,
      urgencyReason: urgencyReason ?? this.urgencyReason,
      status: status ?? this.status,
      resolutionNote: resolutionNote ?? this.resolutionNote,
      reportCount: reportCount ?? this.reportCount,
      residentConfirmations:
          residentConfirmations ?? this.residentConfirmations,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class SubmissionOutcome {
  const SubmissionOutcome({
    required this.cluster,
    required this.triage,
    required this.wasDeduplicated,
  });

  final IssueCluster cluster;
  final TriageResult triage;
  final bool wasDeduplicated;
}

class SectionInfo {
  const SectionInfo({
    required this.id,
    required this.name,
    required this.accessCode,
  });

  final String id;
  final String name;
  final String accessCode;
}
