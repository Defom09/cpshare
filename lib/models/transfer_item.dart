import 'dart:convert';

import 'package:flutter/foundation.dart';

enum TransferKind { text, image, file }

enum TransferDirection { incoming, outgoing }

class TransferItem {
  TransferItem({
    required this.id,
    required this.kind,
    required this.direction,
    required this.createdAt,
    this.text,
    this.fileName,
    this.mimeType,
    this.localPath,
    this.sizeBytes,
  });

  final String id;
  final TransferKind kind;
  final TransferDirection direction;
  final DateTime createdAt;
  final String? text;
  final String? fileName;
  final String? mimeType;
  final String? localPath;
  final int? sizeBytes;

  bool get isMedia => kind == TransferKind.image || kind == TransferKind.file;

  Map<String, dynamic> toJson({bool includeLocalPath = true}) => {
    'id': id,
    'kind': kind.name,
    'direction': direction.name,
    'createdAt': createdAt.toIso8601String(),
    'text': text,
    'fileName': fileName,
    'mimeType': mimeType,
    if (includeLocalPath) 'localPath': localPath,
    'sizeBytes': sizeBytes,
  };

  factory TransferItem.fromJson(Map<String, dynamic> json) {
    return TransferItem(
      id: json['id'] as String,
      kind: TransferKind.values.byName(json['kind'] as String),
      direction: TransferDirection.values.byName(
        json['direction'] as String? ?? 'incoming',
      ),
      createdAt: DateTime.parse(json['createdAt'] as String),
      text: json['text'] as String?,
      fileName: json['fileName'] as String?,
      mimeType: json['mimeType'] as String?,
      localPath: json['localPath'] as String?,
      sizeBytes: json['sizeBytes'] as int?,
    );
  }

  TransferItem copyWith({
    String? localPath,
    TransferDirection? direction,
    bool clearLocalPath = false,
  }) {
    return TransferItem(
      id: id,
      kind: kind,
      direction: direction ?? this.direction,
      createdAt: createdAt,
      text: text,
      fileName: fileName,
      mimeType: mimeType,
      localPath: clearLocalPath ? null : localPath ?? this.localPath,
      sizeBytes: sizeBytes,
    );
  }

  @override
  String toString() =>
      'TransferItem($id, $kind, ${text ?? fileName ?? localPath})';
}

@immutable
class PairingPayload {
  const PairingPayload({required this.baseUrl, required this.token});

  final String baseUrl;
  final String token;

  Map<String, dynamic> toJson() => {'url': baseUrl, 'token': token};

  factory PairingPayload.fromJson(Map<String, dynamic> json) {
    return PairingPayload(
      baseUrl: (json['url'] as String).replaceAll(RegExp(r'/$'), ''),
      token: json['token'] as String,
    );
  }

  String toQrString() => jsonEncode(toJson());
}
