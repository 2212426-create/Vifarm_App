/// createdBy is immutable creation provenance. Legacy groups without ownerId
/// still belong to their creator; an explicit invalid owner must fail closed.
String? groupOwnerId(Map<String, dynamic>? data) {
  if (data == null) return null;
  final value = data.containsKey('ownerId')
      ? data['ownerId']
      : data['createdBy'];
  return value is String && value.isNotEmpty ? value : null;
}

int? groupOwnershipRevision(Map<String, dynamic>? data) {
  if (data == null) return null;
  if (!data.containsKey('ownershipRevision')) return 0;
  final value = data['ownershipRevision'];
  return value is int && value >= 0 ? value : null;
}
