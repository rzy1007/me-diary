import '../util/fmt.dart';

/// AI 返回的一条日程草稿（落库前形态）
class AiScheduleDraft {
  AiScheduleDraft({
    required this.title,
    this.date,
    this.startTime,
    this.endTime,
    this.granularity = 'day',
    this.location,
    this.detail,
    this.confidence = 0.5,
  });

  final String title;
  final String? date;
  final String? startTime;
  final String? endTime;
  final String granularity;
  final String? location;
  final String? detail;
  final double confidence;

  int? get startMin => startTime == null ? null : hmToMinutes(startTime!);
  int? get endMin => endTime == null ? null : hmToMinutes(endTime!);
}

/// 一条记录整理后的全部产物
class AiOutcome {
  AiOutcome({
    required this.title,
    required this.keywords,
    required this.summary,
    required this.article,
    required this.schedules,
    this.openQuestions = const [],
  });

  final String title;
  final List<String> keywords;
  final String summary;

  /// 已把 [图片] 还原成 ![](att:<id>)
  final String article;
  final List<AiScheduleDraft> schedules;
  final List<String> openQuestions;
}
