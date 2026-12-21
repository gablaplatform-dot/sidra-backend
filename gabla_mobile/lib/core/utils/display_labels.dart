final _uuid = RegExp(
  r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  caseSensitive: false,
);
final _cuid = RegExp(r'^c(?=.*[0-9])[a-z0-9]{24}$');
final _ulid = RegExp(r'^[0-7][0-9A-HJKMNP-TV-Z]{25}$');

/// Display-only guard for named entities; never use this for routes or refs.
String? entityDisplayName(Object? value, {Iterable<Object?> ids = const []}) {
  if (value is! String) return null;
  final name = value.trim();
  if (name.isEmpty ||
      {'null', 'undefined'}.contains(name.toLowerCase()) ||
      ids.any((id) => id is String && id.trim() == name) ||
      _uuid.hasMatch(name) ||
      _cuid.hasMatch(name.toLowerCase()) ||
      _ulid.hasMatch(name)) {
    return null;
  }
  return name;
}

/// Only handles explicitly formatted backend enum labels, not free text.
String? enumDisplayLabel(Object? value) {
  final code = entityDisplayName(value);
  if (code == null || !RegExp(r'^[a-z]+(?:_[a-z]+)*$').hasMatch(code)) {
    return null;
  }
  final words = code.replaceAll('_', ' ');
  return words[0].toUpperCase() + words.substring(1);
}
