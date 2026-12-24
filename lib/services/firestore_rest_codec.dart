/// Pure-Dart bidirectional converter between plain JSON maps (used by
/// [CloudSyncSnapshot]) and Cloud Firestore REST API v1 `fields` wire format.
class FirestoreRestCodec {
  FirestoreRestCodec._();

  /// Encodes a plain JSON map into Firestore REST v1 `fields` map.
  static Map<String, dynamic> toFirestoreFields(Map<String, dynamic> data) {
    final fields = <String, dynamic>{};
    for (final entry in data.entries) {
      fields[entry.key] = encodeValue(entry.value);
    }
    return fields;
  }

  /// Decodes a Firestore REST v1 `fields` map back into plain Dart JSON objects.
  static Map<String, dynamic> fromFirestoreFields(Map<String, dynamic> fields) {
    final out = <String, dynamic>{};
    for (final entry in fields.entries) {
      if (entry.value is Map) {
        out[entry.key] = decodeValue(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    return out;
  }

  static Map<String, dynamic> encodeValue(dynamic value) {
    if (value == null) {
      return const {'nullValue': null};
    }
    if (value is bool) {
      return {'booleanValue': value};
    }
    if (value is int) {
      return {'integerValue': value.toString()};
    }
    if (value is double) {
      return {'doubleValue': value};
    }
    if (value is String) {
      return {'stringValue': value};
    }
    if (value is List) {
      return {
        'arrayValue': {
          if (value.isNotEmpty)
            'values': value.map(encodeValue).toList(growable: false),
        },
      };
    }
    if (value is Map) {
      final mapFields = <String, dynamic>{};
      value.forEach((k, v) {
        mapFields[k.toString()] = encodeValue(v);
      });
      return {
        'mapValue': {
          if (mapFields.isNotEmpty) 'fields': mapFields,
        },
      };
    }
    return {'stringValue': value.toString()};
  }

  static dynamic decodeValue(Map<String, dynamic> typed) {
    if (typed.containsKey('nullValue')) return null;
    if (typed.containsKey('booleanValue')) return typed['booleanValue'] as bool;
    if (typed.containsKey('integerValue')) {
      final raw = typed['integerValue'];
      if (raw is int) return raw;
      return int.tryParse(raw.toString()) ?? 0;
    }
    if (typed.containsKey('doubleValue')) {
      final raw = typed['doubleValue'];
      if (raw is num) return raw.toDouble();
      return double.tryParse(raw.toString()) ?? 0.0;
    }
    if (typed.containsKey('stringValue')) {
      return typed['stringValue']?.toString() ?? '';
    }
    if (typed.containsKey('timestampValue')) {
      return typed['timestampValue']?.toString() ?? '';
    }
    if (typed.containsKey('arrayValue')) {
      final arr = typed['arrayValue'];
      if (arr is Map && arr['values'] is List) {
        return (arr['values'] as List)
            .whereType<Map>()
            .map((e) => decodeValue(Map<String, dynamic>.from(e)))
            .toList();
      }
      return <dynamic>[];
    }
    if (typed.containsKey('mapValue')) {
      final mapObj = typed['mapValue'];
      if (mapObj is Map && mapObj['fields'] is Map) {
        return fromFirestoreFields(
          Map<String, dynamic>.from(mapObj['fields'] as Map),
        );
      }
      return <String, dynamic>{};
    }
    return null;
  }
}
