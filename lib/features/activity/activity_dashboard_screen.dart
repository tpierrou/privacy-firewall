import 'package:flutter/material.dart';
import '../../domain/activity/observation_snapshot.dart';
import '../../domain/activity/session_insights.dart';
import '../../platform/desktop/native_desktop_service.dart';
import 'activity_controller.dart';
import 'advanced_settings_dialog.dart';
import 'insight_panels.dart';
import 'protection_panel.dart';
import 'record_details.dart';
import 'flag_dialog.dart';
import 'app_blocks.dart';
import 'traffic_panel.dart';
import '../../domain/activity/traffic.dart';

class ActivityDashboardScreen extends StatelessWidget {
  const ActivityDashboardScreen({
    super.key,
    this.service = const NativeDesktopService(),
  });
  final NativeDesktopService service;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: const Color(0xfff4f6f3),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: forest,
            foregroundColor: Colors.white,
            minimumSize: const Size(40, 40),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: forest,
            minimumSize: const Size(40, 40),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      child: _Dashboard(service: service),
    );
  }
}

class _Dashboard extends StatefulWidget {
  const _Dashboard({required this.service});
  final NativeDesktopService service;

  @override
  State<_Dashboard> createState() => _DashboardState();
}

enum _Page {
  protection('Protection', Icons.shield_outlined),
  overview('Overview', Icons.space_dashboard_outlined),
  activity('Activity', Icons.format_list_bulleted),
  services('Destinations', Icons.hub_outlined),
  apps('Applications', Icons.apps),
  flags('Flags & sources', Icons.outlined_flag);

  const _Page(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _DashboardState extends State<_Dashboard> with WidgetsBindingObserver {
  late final ActivityController _controller;
  final _search = TextEditingController();
  final _destinationSearch = TextEditingController();
  _Page? _returnPage;
  _Page _page = _Page.protection;
  bool _byService = false;
  bool _byVolume = false;
  String? _category;
  ProtectionMode _selection = ProtectionMode.observeOnly;
  bool _ipOnly = false;
  int _shown = 60;
  RecordFilter _filter = RecordFilter.all;
  int _activityVisit = 0;
  ({String app, String host})? _pair;
  String? _scopeLabel;
  bool Function(ObservedConnection)? _scope;
  static const categories = [
    'Analytics',
    'Advertising',
    'Data broker',
    'User-defined',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = ActivityController(widget.service)..initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _search.dispose();
    _destinationSearch.dispose();
    super.dispose();
  }

  void _navigate(_Page page) {
    if (page == _Page.activity) {
      _explore(RecordFilter.all, direct: true);
      return;
    }
    setState(() {
      _returnPage = null;
      _page = page;
    });
  }

  void _explore(
    RecordFilter filter, {
    String? label,
    bool direct = false,
    bool Function(ObservedConnection)? where,
  }) {
    setState(() {
      if (direct) {
        _returnPage = null;
      } else if (_page != _Page.activity) {
        _returnPage = _page;
      }
      _page = _Page.activity;
      _filter = filter;
      _activityVisit++;
      _pair = null;
      _scope = where;
      _scopeLabel = label;
      _shown = 60;
      _search.clear();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final s = _controller.snapshot;
      final wide = MediaQuery.sizeOf(context).width >= 900;
      return Scaffold(
        body: Row(
          children: [
            if (wide) _sidebar(),
            Expanded(
              child: Column(
                children: [
                  _toolbar(s),
                  if (_controller.readError ??
                          _controller.message ??
                          s?.lastError ??
                          s?.dnsNotice
                      case final error?)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      color: const Color(0xffffebce),
                      child: Semantics(liveRegion: true, child: Text(error)),
                    ),
                  Expanded(
                    child: s == null
                        ? Center(
                            child: Text(
                              _controller.readError == null
                                  ? 'Reading local observation status…'
                                  : 'Local data unavailable',
                            ),
                          )
                        : _content(s),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                height: 66,
                selectedIndex: _page.index,
                onDestinationSelected: (index) =>
                    _navigate(_Page.values[index]),
                destinations: [
                  for (final p in _Page.values)
                    NavigationDestination(
                      icon: Icon(p.icon),
                      label: switch (p) {
                        _Page.services => 'Hosts',
                        _Page.flags => 'Flags',
                        _Page.apps => 'Apps',
                        _ => p.label,
                      },
                    ),
                ],
              ),
      );
    },
  );

  Widget _sidebar() => Container(
    width: 212,
    color: const Color(0xff102f2b),
    padding: const EdgeInsets.fromLTRB(12, 26, 12, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 8),
          child: Row(
            children: [
              Image(
                image: AssetImage('assets/privacy_firewall_logo.png'),
                width: 31,
                height: 31,
                excludeFromSemantics: true,
              ),
              SizedBox(width: 9),
              Flexible(
                child: Text(
                  'Privacy Firewall',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (final p in _Page.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Material(
                      color: _page == p
                          ? const Color(0xffd0eedc)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        dense: true,
                        selected: _page == p,
                        iconColor: Colors.white70,
                        textColor: Colors.white,
                        selectedColor: forest,
                        leading: Icon(p.icon, size: 20),
                        horizontalTitleGap: 10,
                        minLeadingWidth: 20,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        title: Text(
                          p.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        onTap: () => _navigate(p),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Divider(color: Color(0xff3d5952)),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8, horizontal: 7),
          child: Row(
            children: [
              Icon(Icons.laptop_mac, color: mint, size: 16),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Stored on this Mac',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _toolbar(ObservationSnapshot? s) {
    final onProtection = _page == _Page.protection;
    final status = _controller.readError != null
        ? 'Status unavailable'
        : s?.statusLabel ?? 'Reading status…';
    return Material(
      color: Colors.white,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: hairline)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            if (onProtection)
              const Expanded(
                child: Text(
                  'Network protection',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: forest,
                  ),
                ),
              )
            else ...[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _page = _Page.protection),
                    icon: Icon(
                      s?.dnsBlockingEnabled == true
                          ? Icons.shield_outlined
                          : s?.running == true
                          ? Icons.visibility_outlined
                          : Icons.power_settings_new,
                    ),
                    label: Text('$status  ·  Protection'),
                  ),
                ),
              ),
              if (s != null && s.canStop)
                OutlinedButton.icon(
                  onPressed: _controller.busy ? null : _controller.stop,
                  icon: const Icon(Icons.stop_rounded),
                  label: Text(s.stopLabel),
                ),
              const SizedBox(width: 8),
            ],
            IconButton(
              onPressed: s == null || _controller.busy
                  ? null
                  : () => _openAdvancedSettings(s),
              tooltip: 'Advanced settings',
              icon: const Icon(Icons.settings_outlined, size: 20),
            ),
            IconButton(
              onPressed: _controller.busy
                  ? null
                  : () {
                      _controller.refresh();
                      if (_controller.viewingArchive &&
                          _page != _Page.protection &&
                          _page != _Page.flags) {
                        _controller.refreshArchive();
                      }
                    },
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh, size: 19),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(ObservationSnapshot s) {
    final showsRecords = _page != _Page.flags && _page != _Page.protection;
    final archived = showsRecords && _controller.viewingArchive;
    final archiveCutoff = DateTime.now().subtract(
      Duration(days: s.archiveDays),
    );
    final records = archived
        ? _controller.archivedRecords
              .where((row) => !row.lastSeen.isBefore(archiveCutoff))
              .toList()
        : s.connections;
    final children = switch (_page) {
      _Page.protection => [_protection(s)],
      _Page.overview => _overview(s, records, SessionInsights(records)),
      _Page.activity => _activity(records),
      _Page.apps => _applications(s, records),
      _Page.services => _destinations(s, SessionInsights(records)),
      _Page.flags => _sources(s),
    };
    if (showsRecords && s.archiveAvailable) {
      children.insertAll(0, [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              label: const Text('Recent activity'),
              selected: !archived,
              onSelected: (_) => _controller.selectHistory(false),
            ),
            ChoiceChip(
              label: Text('${s.archiveDays}-day flagged history'),
              selected: archived,
              onSelected: (_) => _controller.selectHistory(true),
            ),
          ],
        ),
        if (archived && _controller.loadingArchive)
          const LinearProgressIndicator(),
        if (archived && _controller.archiveError != null)
          Text(_controller.archiveError!),
        const SizedBox(height: 12),
      ]);
    }
    if (s.blockOnly && showsRecords) {
      children.insert(
        0,
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Block only is on. This view shows earlier activity.',
            style: TextStyle(color: forest, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }
    if (_page == _Page.activity && _returnPage != null) {
      children.insert(
        0,
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.arrow_back, size: 17),
            label: Text('Back to ${_returnPage!.label}'),
            onPressed: () => _navigate(_returnPage!),
          ),
        ),
      );
    }
    return ListView.builder(
      key: PageStorageKey((
        _page,
        archived,
        _page == _Page.activity ? _activityVisit : 0,
      )),
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
      itemCount: children.length,
      itemBuilder: (_, i) => children[i],
    );
  }

  Widget _protection(ObservationSnapshot s) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 840),
      child: ProtectionPanel(
        controller: _controller,
        snapshot: s,
        selection: _selection,
        ipOnly: _ipOnly,
        onModeChanged: (mode) => setState(() => _selection = mode),
        onIPChanged: (value) => setState(() => _ipOnly = value),
        openSettings: () => _openAdvancedSettings(s),
        openOverview: () {
          _controller.selectHistory(false);
          _navigate(_Page.overview);
        },
      ),
    ),
  );

  Widget _title(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: forest,
            fontWeight: FontWeight.w700,
            fontSize: 29,
            letterSpacing: -.8,
          ),
        ),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(color: muted)),
      ],
    ),
  );
  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: forest,
      ),
    ),
  );

  List<Widget> _overview(
    ObservationSnapshot s,
    List<ObservedConnection> records,
    SessionInsights insights,
  ) {
    final groups = ranked(insights.services, (k) => k.name);
    final measured = _controller.viewingArchive
        ? !_controller.loadingArchive
        : s.hasSample || records.isNotEmpty;
    final last = s.lastSampleAt;
    return [
      _title(
        'Privacy overview',
        _controller.viewingArchive
            ? 'Flagged and blocked when saved'
            : last == null
            ? 'Local network activity on this Mac'
            : 'Last updated ${clockLabel(last, seconds: true)}',
      ),
      LayoutBuilder(
        builder: (context, c) {
          final items = [
            ('DNS lookups', Icons.dns_outlined, RecordFilter.dns),
            ('Connections', Icons.swap_horiz, RecordFilter.connections),
            ('Flagged records', Icons.outlined_flag, RecordFilter.flagged),
            ('Blocked records', Icons.block_outlined, RecordFilter.blocked),
          ];
          final columns = c.maxWidth < 480 ? 2 : 4;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, icon, filter) in items)
                SizedBox(
                  width: (c.maxWidth - 8 * (columns - 1)) / columns,
                  child: SessionMetric(
                    label: label,
                    icon: icon,
                    value: measured
                        ? records.where(filter.includes).length.toString()
                        : 'Unavailable',
                    onTap: () => _explore(filter),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 14),
      if (!_controller.viewingArchive)
        ActivityTimeline(
          snapshot: s,
          onInterval: (interval) => _explore(
            RecordFilter.all,
            label: '${clockLabel(interval.start)}–${clockLabel(interval.end)}',
            where: interval.includes,
          ),
        ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, c) {
          final coverage = _categoriesPanel(s, records);
          final services = InsightPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Top matches',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                if (groups.isEmpty)
                  Text(
                    s.hasSample
                        ? 'No matches yet.'
                        : 'Start observation to see matches.',
                  ),
                for (final group in groups.take(3))
                  _serviceTile(group, groups.first.value.length),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      _page = _Page.services;
                      _byService = true;
                      _category = null;
                    }),
                    child: const Text('Explore destinations'),
                  ),
                ),
              ],
            ),
          );
          return c.maxWidth >= 740
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: coverage),
                    const SizedBox(width: 12),
                    Expanded(child: services),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [coverage, const SizedBox(height: 12), services],
                );
        },
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _openApplications,
          label: const Text(
            'Top applications',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
          ),
          icon: const Icon(Icons.chevron_right, size: 20),
          iconAlignment: IconAlignment.end,
        ),
      ),
      InsightPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Flagged or blocked DNS lookups and connections'),
            if (insights.flaggedOrBlockedApps.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No flagged or blocked apps yet.'),
              ),
            for (final app in ranked(
              insights.flaggedOrBlockedApps,
              (key) => key,
            ).take(5))
              ListTile(
                title: Text(app.value.first.processLabel),
                trailing: Text('${app.value.length}'),
                onTap: () => _explore(
                  RecordFilter.all,
                  label: app.value.first.processLabel,
                  where: (row) =>
                      row.applicationKey == app.key && row.flaggedOrBlocked,
                ),
              ),
          ],
        ),
      ),
      _heading('Recently flagged'),
      if (!records.any((r) => r.isFlagged))
        const Text('No flagged activity yet.'),
      for (final row in records.where((r) => r.isFlagged).take(4))
        _connectionTile(row),
    ];
  }

  Widget _categoriesPanel(
    ObservationSnapshot s,
    List<ObservedConnection> records,
  ) {
    final measured = s.hasSample || records.isNotEmpty;
    return InsightPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Activity by category',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const Text(
            'A record can match several categories.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          for (final category in [...categories, 'Tracking', 'Other listed'])
            Builder(
              builder: (context) {
                final count = records
                    .where((r) => r.flags.any((f) => f.category == category))
                    .length;
                final hasRules =
                    s.lists.covers(category) ||
                    count > 0 ||
                    s.rules.any((rule) => rule.category == category);
                final label = category == 'User-defined'
                    ? 'Personal flags'
                    : category;
                final value = !hasRules
                    ? 'No rules'
                    : !measured
                    ? 'Awaiting data'
                    : '$count';
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      if (hasRules && measured) {
                        _explore(
                          RecordFilter.flagged,
                          label: label,
                          where: (r) =>
                              r.flags.any((f) => f.category == category),
                        );
                      } else {
                        setState(() {
                          _byService = true;
                          _category = category;
                          _page = _Page.services;
                        });
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(label)),
                              Text(
                                value,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: records.isEmpty ? 0 : count / records.length,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(4),
                            color: forest,
                            backgroundColor: const Color(0xffe6ede8),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  RankedRecordTile _serviceTile(
    MapEntry<ServiceKey, List<ObservedConnection>> group,
    int maxCount,
  ) {
    final key = group.key, rows = group.value;
    final apps = rows.map((r) => r.applicationKey).toSet().length;
    final hosts = rows.map((r) => r.destination).toSet().length;
    return RankedRecordTile(
      title: key.name,
      subtitle:
          '${key.origin == 'user' ? 'Personal label' : 'Catalog'} · ${key.category} · $apps ${apps == 1 ? 'process' : 'processes'} · $hosts ${hosts == 1 ? 'destination' : 'destinations'}',
      count: rows.length,
      maxCount: maxCount,
      icon: Icons.hub_outlined,
      onTap: () => _explore(
        RecordFilter.flagged,
        label: '${key.name} · ${key.category}',
        where: (r) => r.flags.any((f) => serviceKey(f) == key),
      ),
    );
  }

  List<Widget> _destinations(ObservationSnapshot s, SessionInsights insights) {
    final groups = ranked(
      insights.services,
      (k) => k.name,
    ).where((g) => _category == null || g.key.category == _category).toList();
    final query = _destinationSearch.text.trim().toLowerCase();
    final hosts = ranked(
      insights.destinations,
      (k) => k,
    ).where((entry) => entry.key.toLowerCase().contains(query)).toList();
    final knownCategories = {
      ...categories,
      'Tracking',
      'Other listed',
      ...s.rules.map((r) => r.category),
    };
    return [
      _title(
        'Destinations',
        'Select a destination to see which apps contacted it.',
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Domains & IPs')),
            ButtonSegment(value: true, label: Text('Flag matches')),
          ],
          selected: {_byService},
          onSelectionChanged: (v) => setState(() => _byService = v.single),
        ),
      ),
      if (_byService) ...[
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final category in <String?>[null, ...knownCategories])
              ChoiceChip(
                label: Text(category ?? 'All categories'),
                selected: _category == category,
                onSelected: (_) => setState(() => _category = category),
              ),
          ],
        ),
        _heading('Matches by source'),
        if (groups.isEmpty)
          InsightPanel(
            child: Text(
              _category != null &&
                      !s.lists.covers(_category!) &&
                      !s.rules.any((r) => r.category == _category)
                  ? 'No ${_category!.toLowerCase()} rules enabled.'
                  : 'No matches in this category.',
            ),
          ),
        for (final group in groups)
          _serviceTile(group, groups.first.value.length),
      ] else ...[
        const SizedBox(height: 14),
        TextField(
          controller: _destinationSearch,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: 'Search domains or IPs',
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_destinationSearch.clear),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        if (hosts.isEmpty)
          InsightPanel(
            child: Text(
              query.isEmpty
                  ? 'No destinations in this history.'
                  : 'No matching domains or IPs.',
            ),
          ),
        for (final group in hosts)
          RankedRecordTile(
            title: group.key,
            subtitle:
                '${group.value.map((r) => r.processLabel).toSet().take(3).join(' · ')} · ${group.value.where((r) => r.blocked).length} blocked',
            count: group.value.length,
            maxCount: hosts.first.value.length,
            icon: Icons.language,
            onTap: () => _explore(
              RecordFilter.all,
              label: group.key,
              where: (r) => r.destination == group.key,
            ),
          ),
      ],
    ];
  }

  void _openApplications() => setState(() => _page = _Page.apps);

  List<Widget> _applications(
    ObservationSnapshot s,
    List<ObservedConnection> records,
  ) {
    final traffic = TrafficSummary(records);
    final groups = <String, List<ObservedConnection>>{};
    for (final record in records) {
      groups.putIfAbsent(record.applicationKey, () => []).add(record);
    }
    final apps = ranked(groups, (k) => k);
    final maxCount = apps.isEmpty ? 1 : apps.first.value.length;
    if (_byVolume) {
      apps.sort((a, b) {
        final bytes = (traffic.apps[b.key]?.total ?? -1).compareTo(
          traffic.apps[a.key]?.total ?? -1,
        );
        return bytes == 0 ? a.key.compareTo(b.key) : bytes;
      });
    }
    return [
      _title('Applications', 'Select an app to explore its destinations.'),
      TrafficPanel(
        snapshot: s,
        summary: traffic,
        archived: _controller.viewingArchive,
      ),
      const SizedBox(height: 14),
      if (traffic.apps.isNotEmpty)
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Most records'),
              selected: !_byVolume,
              onSelected: (_) => setState(() => _byVolume = false),
            ),
            ChoiceChip(
              label: const Text('Most data'),
              selected: _byVolume,
              onSelected: (_) => setState(() => _byVolume = true),
            ),
          ],
        ),
      if (apps.isEmpty)
        const InsightPanel(
          child: Text(
            'Choose an observation mode in Protection to see app activity.',
          ),
        ),
      for (final app in apps)
        RankedRecordTile(
          title: app.value.first.processLabel,
          subtitle:
              '${traffic.apps[app.key] == null ? "" : "${traffic.apps[app.key]!.label} · "}'
              '${app.value.map((r) => r.destination).toSet().length} destinations · ${app.value.where((r) => r.isFlagged).length} flagged · ${app.value.where((r) => r.blocked).length} blocked',
          count: _byVolume
              ? traffic.apps[app.key]?.total ?? 0
              : app.value.length,
          maxCount: _byVolume
              ? traffic.apps[apps.first.key]?.total ?? 0
              : maxCount,
          valueLabel: _byVolume
              ? (traffic.apps[app.key] == null
                    ? 'No report'
                    : formatBytes(traffic.apps[app.key]!.total))
              : null,
          icon: Icons.apps,
          onTap: () => _explore(
            RecordFilter.all,
            label: app.value.first.processLabel,
            where: (r) => r.applicationKey == app.key,
          ),
        ),
    ];
  }

  List<Widget> _activity(List<ObservedConnection> records) {
    final query = _search.text.trim().toLowerCase();
    final rows = records
        .where(
          (r) =>
              _filter.includes(r) &&
              (_scope?.call(r) ?? true) &&
              (query.isEmpty ||
                  [
                    r.appName,
                    r.processLabel,
                    r.applicationKey,
                    r.destination,
                    if (r.aliasTarget != null) r.aliasTarget!,
                    r.remoteAddress,
                    r.state,
                    ...r.flags.map((f) => f.name),
                  ].any((v) => v.toLowerCase().contains(query))),
        )
        .toList();
    final pairs = <({String app, String host}), List<ObservedConnection>>{};
    if (_scope != null) {
      for (final row in rows) {
        final key = (app: row.applicationKey, host: row.destination);
        pairs.putIfAbsent(key, () => []).add(row);
      }
    }
    final traffic = TrafficSummary(_scope == null ? const [] : rows);
    final rankedPairs = ranked(pairs, (k) => '${k.app} ${k.host}');
    if (_byVolume) {
      rankedPairs.sort(
        (a, b) => (traffic.pairs[b.key]?.total ?? -1).compareTo(
          traffic.pairs[a.key]?.total ?? -1,
        ),
      );
    }
    final topPairs = rankedPairs.take(4);
    final pair = _pair;
    final visible = pair == null
        ? rows
        : rows
              .where(
                (r) =>
                    r.applicationKey == pair.app && r.destination == pair.host,
              )
              .toList();
    return [
      _title(
        'Network activity',
        'Select a record to inspect it, add a flag or block a destination.',
      ),
      TextField(
        autocorrect: false,
        enableSuggestions: false,
        controller: _search,
        decoration: InputDecoration(
          labelText: 'Search apps, domains or services',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _search.clear()),
                ),
        ),
        onChanged: (_) => setState(() {
          _pair = null;
          _shown = 60;
        }),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final f in RecordFilter.values)
            ChoiceChip(
              label: Text(f.label),
              selected: _filter == f,
              onSelected: (_) => setState(() {
                _filter = f;
                _pair = null;
                _shown = 60;
              }),
            ),
        ],
      ),
      if (_scopeLabel != null)
        Align(
          alignment: Alignment.centerLeft,
          child: InputChip(
            label: Text(_scopeLabel!),
            onDeleted: () => setState(() {
              _pair = null;
              _scope = null;
              _scopeLabel = null;
              _shown = 60;
            }),
          ),
        ),
      if (_scope != null && pair == null && pairs.isNotEmpty)
        InsightPanel(
          padding: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Top app–destination pairs',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final group in topPairs)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.account_tree_outlined),
                  title: Text(
                    '${group.value.first.processLabel} → ${group.key.host}',
                  ),
                  subtitle: Text(
                    '${group.value.where((r) => r.isDNS).length} DNS lookups · ${group.value.where((r) => !r.isDNS).length} connections'
                    '${traffic.pairs[group.key] == null ? "" : " · ${traffic.pairs[group.key]!.label}"}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() {
                    _pair = group.key;
                    _shown = 60;
                  }),
                ),
            ],
          ),
        ),
      if (pair != null)
        Align(
          alignment: Alignment.centerLeft,
          child: InputChip(
            label: Text(
              '${pair.app} → ${pair.host}',
              overflow: TextOverflow.ellipsis,
            ),
            onDeleted: () => setState(() => _pair = null),
          ),
        ),
      Row(
        children: [
          Expanded(
            child: Text(
              '${visible.length} matching ${visible.length == 1 ? 'record' : 'records'}',
              style: const TextStyle(color: muted),
            ),
          ),
          TextButton(
            onPressed: _controller.busy ? null : _confirmClear,
            child: const Text('Clear activity history'),
          ),
        ],
      ),
      if (visible.isEmpty)
        InsightPanel(
          child: Column(
            children: [
              Text(
                records.isEmpty
                    ? _controller.viewingArchive
                          ? 'No saved flags or blocks yet.'
                          : _controller.snapshot!.running
                          ? 'Waiting for activity…'
                          : 'Start observation to see activity.'
                    : 'No records match these filters.',
              ),
              if (records.isNotEmpty)
                TextButton(
                  onPressed: () => _explore(RecordFilter.all),
                  child: const Text('Reset filters'),
                ),
              if (records.isEmpty &&
                  !_controller.viewingArchive &&
                  !_controller.snapshot!.running)
                TextButton(
                  onPressed: () => _navigate(_Page.protection),
                  child: const Text('Open protection'),
                ),
            ],
          ),
        ),
      for (final row in visible.take(_shown)) _connectionTile(row),
      if (visible.length > _shown)
        TextButton(
          onPressed: () => setState(() => _shown += 60),
          child: Text(
            'Show more records (${visible.length - _shown} remaining)',
          ),
        ),
    ];
  }

  List<Widget> _sources(ObservationSnapshot s) => [
    _title(
      'Flags & sources',
      'Flags highlight activity. Manage blocking in Protection.',
    ),
    Row(
      children: [
        Expanded(child: _heading('Your flags')),
        FilledButton.icon(
          onPressed: _controller.busy ? null : () => _addFlag(),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add flag'),
        ),
      ],
    ),
    if (!s.rules.any((f) => f.isUserRule))
      const Padding(
        padding: EdgeInsets.only(top: 10),
        child: InsightPanel(
          child: Text('Add a domain or IP to highlight it in Activity.'),
        ),
      ),
    for (final f in s.rules.where((f) => f.isUserRule)) _ruleTile(f),
    _heading('Built-in rules'),
    const Text(
      'These analytics labels use provider documentation.',
      style: TextStyle(color: muted),
    ),
    for (final f in s.rules.where((f) => !f.isUserRule)) _ruleTile(f),
    if (s.lists.available) ...[
      _heading('More sources'),
      InsightPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Blocklists · ${s.lists.level}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              s.lists.brokerCount == 0
                  ? 'Data broker registry is off.'
                  : '${s.lists.brokerCount} broker websites imported.',
            ),
            TextButton(
              onPressed: () => _navigate(_Page.protection),
              child: const Text('Open protection'),
            ),
          ],
        ),
      ),
    ],
  ];

  Future<void> _addFlag([String? destination]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          FlagDialog(controller: _controller, destination: destination),
    );
    if (mounted && saved == true) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Flag saved on this Mac.')));
    }
  }

  Widget _ruleTile(EndpointFlag f) => Card(
    elevation: 0,
    color: Colors.white,
    child: ExpansionTile(
      key: PageStorageKey(f.id),
      leading: const Icon(Icons.outlined_flag),
      title: Text(f.name),
      subtitle: Text('${f.pattern} · ${f.category}'),
      childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(f.reason),
        if (f.sourceUrl != null)
          SelectableText(f.sourceUrl!, key: PageStorageKey('source-${f.id}')),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => _explore(
                RecordFilter.flagged,
                label: f.pattern,
                where: (r) => r.flags.any((flag) => flag.id == f.id),
              ),
              child: const Text('See matching records'),
            ),
            if (f.isUserRule)
              TextButton(
                onPressed: _controller.busy
                    ? null
                    : () => _controller.removeFlag(f.id),
                child: const Text('Remove flag'),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _connectionTile(ObservedConnection row) {
    final names = row.flags.map((f) => f.name).toSet().join(', ');
    return Card(
      color: Colors.white,
      elevation: 0,
      child: ListTile(
        leading: Icon(
          row.blocked
              ? Icons.block_outlined
              : row.isDNS
              ? Icons.dns_outlined
              : Icons.swap_horiz,
          color: row.blocked ? const Color(0xff964833) : muted,
        ),
        title: Text(
          row.isDNS
              ? '${row.destination} · DNS'
              : '${row.destination}:${row.remotePort}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${row.processLabel} · ${_controller.viewingArchive ? '${MaterialLocalizations.of(context).formatShortDate(row.lastSeen)} ' : ''}${clockLabel(row.lastSeen, seconds: true)}\n${row.state}${row.measured ? " · ↓ ${formatBytes(row.bytesIn!)} ↑ ${formatBytes(row.bytesOut!)}" : ""}${names.isEmpty ? '' : ' · $names'}',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _details(row),
      ),
    );
  }

  Future<void> _details(ObservedConnection row) async {
    final action = await showRecordDetails(context, row, _controller.snapshot!);
    if (!mounted || action == null) return;
    if (action != RecordAction.flag) {
      await changeAppBlock(
        context,
        _controller,
        row.blockTarget!,
        enabled: action == RecordAction.block,
      );
      return;
    }
    await _addFlag(row.destination);
  }

  Future<void> _openAdvancedSettings(ObservationSnapshot snapshot) async {
    final limits = await showDialog<ActivityRetentionLimits>(
      context: context,
      builder: (context) => AdvancedSettingsDialog(snapshot: snapshot),
    );
    if (!mounted || limits == null) return;
    await _controller.updateActivityLimits(limits);
  }

  Future<void> _confirmClear() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all recent and saved activity?'),
        content: const Text(
          'Deletes recent activity and saved history from this Mac. Your rules stay in place. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear all history'),
          ),
        ],
      ),
    );
    if (clear == true) await _controller.clear();
  }
}
