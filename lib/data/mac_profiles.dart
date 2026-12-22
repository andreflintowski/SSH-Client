import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/host.dart';

/// Private import is append-only. Reject unknown fields, including credentials.
List<Host> parseMacProfiles(String source) {
  const invalid = FormatException('Invalid Mac profiles');
  if (source.length > 4096) throw invalid;
  final root = jsonDecode(source);
  if (root is! Map || root.length != 2 || root['version'] != 1) throw invalid;
  final rows = root['profiles'];
  if (rows is! List || rows.length != 2) throw invalid;
  final names = {'Mac mini', 'MacBook Air'};
  final addresses = <String>{};
  final random = Random.secure();
  return rows.map((row) {
    if (row is! Map || row.length != 2) throw invalid;
    final label = row['label'];
    final address = row['hostname'];
    if (label is! String || !names.remove(label) || address is! String) {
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
