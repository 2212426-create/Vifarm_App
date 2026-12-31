/// Model đại diện cho một video quảng cáo (Sponsored Video Ads)
class AdModel {
  final String adId;
  final String videoUri;
  final String sponsorName;
  final String description;
  final String ctaText;
  final String targetUrl;
  final String thumbnail;
  final String status;
  final int startDate;
  final int endDate;

  bool get hasValidSchedule => startDate >= 0 && endDate > startDate;

  static bool _httpsUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  bool isEligibleAt(int now) =>
      status == 'active' &&
      hasValidSchedule &&
      now >= startDate &&
      now < endDate &&
      _httpsUrl(videoUri) &&
      _httpsUrl(targetUrl);

  AdModel({
    required this.adId,
    required this.videoUri,
    required this.sponsorName,
    required this.description,
    this.ctaText = 'Tìm hiểu thêm',
    required this.targetUrl,
    required this.thumbnail,
    required this.status,
    required this.startDate,
    required this.endDate,
  });

  factory AdModel.fromMap(Map<String, dynamic> map, String id) {
    String text(String primary, String legacy, String fallback) {
      for (final key in [primary, legacy]) {
        final value = map[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
      return fallback;
    }

    int timestamp(String key) {
      final value = map[key];
      return value is num &&
              value.isFinite &&
              value >= 0 &&
              value <= 8640000000000000 &&
              value == value.truncateToDouble()
          ? value.toInt()
          : -1;
    }

    return AdModel(
      adId: id,
      videoUri: text('videoUrl', 'videoUri', ''),
      sponsorName: text('advertiserName', 'sponsorName', 'Tài trợ'),
      description: map['description'] as String? ?? '',
      ctaText: map['ctaText'] as String? ?? 'Tìm hiểu thêm',
      targetUrl: text('targetUrl', 'targetUrl', ''),
      thumbnail: text('thumbnail', 'thumbnailUri', ''),
      status: map['status'] as String? ?? '',
      startDate: timestamp('startDate'),
      endDate: timestamp('endDate'),
    );
  }

  Map<String, dynamic> toMap() => {
    'videoUrl': videoUri,
    'videoUri': videoUri,
    'advertiserName': sponsorName,
    'sponsorName': sponsorName,
    'description': description,
    'ctaText': ctaText,
    'targetUrl': targetUrl,
    'thumbnail': thumbnail,
    'status': status,
    'startDate': startDate,
    'endDate': endDate,
  };
}
