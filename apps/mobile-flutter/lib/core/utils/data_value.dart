import 'package:cloud_firestore/cloud_firestore.dart';

/// Known legacy numeric encodings; never interpret formatted currency strings.
num? dataNumber(dynamic value) {
  final number = value is num
      ? value
      : value is String
      ? num.tryParse(value.trim())
      : null;
  return number?.isFinite == true ? number : null;
}

int dataTimestamp(dynamic value) => value is Timestamp
    ? value.millisecondsSinceEpoch
    : value is DateTime
    ? value.millisecondsSinceEpoch
    : dataNumber(value)?.toInt() ?? 0;
