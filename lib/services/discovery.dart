import 'dart:io';
import 'dart:math';

import 'package:network_info_plus/network_info_plus.dart';

import '../models/transfer_item.dart';

const int kSharePort = 8787;

class DiscoveryService {
  DiscoveryService({NetworkInfo? networkInfo})
    : _networkInfo = networkInfo ?? NetworkInfo();

  final NetworkInfo _networkInfo;

  Future<String?> lanIp() async {
    try {
      final wifi = await _networkInfo.getWifiIP();
      if (wifi != null && wifi.isNotEmpty && wifi != '0.0.0.0') {
        return wifi;
      }
    } catch (_) {}

    try {
      for (final iface in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      )) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<PairingPayload?> buildPayload(String token) async {
    final ip = await lanIp();
    if (ip == null) return null;
    return PairingPayload(baseUrl: 'http://$ip:$kSharePort', token: token);
  }

  static String generateToken({int length = 8}) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    return List.generate(
      length,
      (_) => chars[rng.nextInt(chars.length)],
    ).join();
  }
}
