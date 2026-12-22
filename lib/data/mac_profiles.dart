import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/host.dart';

/// Returns true when [hostname] resolves to a loopback, private LAN, mDNS,
/// or Tailscale tailnet address where unencrypted VNC is generally acceptable.
bool isPrivateOrTailnetHost(String hostname) {
  final trimmed = hostname.trim().toLowerCase();
  if (trimmed.isEmpty) return false;
  if (trimmed == 'localhost' ||
      trimmed.endsWith('.local') ||
      trimmed.endsWith('.ts.net')) {
    return true;
  }
  final ip = InternetAddress.tryParse(trimmed);
  if (ip == null) return false;
  final b = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv4 && b.length == 4) {
    // 100.64.0.0/10 (Tailscale / CGNAT)
    if (b[0] == 100 && b[1] >= 64 && b[1] <= 127) return true;
    // 10.0.0.0/8
    if (b[0] == 10) return true;
    // 172.16.0.0/12
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
    // 192.168.0.0/16
    if (b[0] == 192 && b[1] == 168) return true;
    // 127.0.0.0/8
    if (b[0] == 127) return true;
    return false;
  }
  if (ip.type == InternetAddressType.IPv6 && b.length == 16) {
    if (ip.isLoopback) return true;
    // fc00::/7 (unique local, includes Tailscale fd7a:115c:a1e0::/48)
    if ((b[0] & 0xfe) == 0xfc) return true;
    // fe80::/10 (link-local)
    if (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) return true;
    return false;
  }
  return false;
}

/// Private import is append-only. Reject unknown fields, including credentials.
List<Host> parseMacProfiles(String source) {
  const invalid = FormatException('Invalid Mac profiles');
  if (source.length > 4096) throw invalid;
  final root = jsonDecode(source);
  if (root is! Map || root.length != 2 || root['version'] != 1) throw invalid;
  final rows = root['profiles'];
  if (rows is! List || rows.isEmpty || rows.length > 50) throw invalid;
  final labels = <String>{};
  final addresses = <String>{};
  final random = Random.secure();
  return rows.map((row) {
    if (row is! Map || row.length != 2) throw invalid;
    final rawLabel = row['label'];
    final address = row['hostname'];
    if (rawLabel is! String || address is! String) throw invalid;
    final label = rawLabel.trim();
    if (label.isEmpty ||
        label.length > 64 ||
        !labels.add(label.toLowerCase())) {
      throw invalid;
    }
    final ip = InternetAddress.tryParse(address);
    if (ip == null ||
        ip.type != InternetAddressType.IPv4 ||
        ip.address != address ||
        ip.rawAddress[0] != 100 ||
        ip.rawAddress[1] < 64 ||
        ip.rawAddress[1] > 127 ||
        !addresses.add(address)) {
      throw invalid;
    }
    return Host(
      id: base64Url.encode(List.generate(16, (_) => random.nextInt(256))),
      label: label,
      hostname: address,
      username: '',
    );
  }).toList();
}
