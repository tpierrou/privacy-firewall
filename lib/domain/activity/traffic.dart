import 'observation_snapshot.dart';

String formatBytes(int bytes) {
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB'];
  var amount = bytes.toDouble();
  var unit = 0;
  while (amount >= 1024 && unit < units.length - 1) {
    amount /= 1024;
    unit++;
  }
  return '${amount.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

class Transfer {
  int received = 0;
  int sent = 0;
  int reports = 0;
  int get total => received + sent;

  void add(int incoming, int outgoing) {
    received += incoming;
    sent += outgoing;
    reports++;
  }

  String get label => '↓ ${formatBytes(received)}   ↑ ${formatBytes(sent)}';
}

/// Each retained row is the latest observation of one socket.
class TrafficSummary {
  final apps = <String, Transfer>{};
  final pairs = <({String app, String host}), Transfer>{};
  final totals = Transfer();
  int sockets = 0;

  TrafficSummary(List<ObservedConnection> records) {
    for (final row in records) {
      if (row.isDNS) continue;
      sockets++;
      if (!row.measured) continue;
      final app = row.applicationKey;
      final pair = (app: app, host: row.destination);
      totals.add(row.bytesIn!, row.bytesOut!);
      apps.putIfAbsent(app, Transfer.new).add(row.bytesIn!, row.bytesOut!);
      pairs.putIfAbsent(pair, Transfer.new).add(row.bytesIn!, row.bytesOut!);
    }
  }
}

List<Transfer> trafficBins(
  List<TrafficMinute> samples,
  DateTime end, {
  required int minutes,
  int count = 12,
}) {
  final bins = List.generate(count, (_) => Transfer());
  final last = end.millisecondsSinceEpoch ~/ 60000;
  for (final sample in samples) {
    final age = last - sample.time.millisecondsSinceEpoch ~/ 60000;
    if (age < 0 || age >= minutes) continue;
    bins[(minutes - 1 - age) * count ~/ minutes].add(
      sample.received,
      sample.sent,
    );
  }
  return bins;
}
