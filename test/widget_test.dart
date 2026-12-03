import 'package:flutter_test/flutter_test.dart';

import 'package:cp_share/models/transfer_item.dart';

void main() {
  test('PairingPayload round-trip', () {
    const payload = PairingPayload(
      baseUrl: 'http://192.168.1.10:8787',
      token: 'ABCD1234',
    );
    final parsed = PairingPayload.fromJson(payload.toJson());
    expect(parsed.baseUrl, payload.baseUrl);
    expect(parsed.token, payload.token);
    expect(payload.toQrString(), contains('ABCD1234'));
  });

  test('TransferItem json', () {
    final item = TransferItem(
      id: '1',
      kind: TransferKind.text,
      direction: TransferDirection.outgoing,
      createdAt: DateTime.utc(2026, 1, 1),
      text: 'hello',
    );
    final again = TransferItem.fromJson(item.toJson());
    expect(again.text, 'hello');
    expect(again.kind, TransferKind.text);
  });
}
