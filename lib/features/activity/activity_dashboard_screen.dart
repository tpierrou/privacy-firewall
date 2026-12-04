import 'package:flutter/material.dart';
import '../../domain/activity/observation_snapshot.dart';
import '../../domain/activity/session_insights.dart';
import '../../platform/desktop/native_desktop_service.dart';
import 'activity_controller.dart';
import 'insight_panels.dart';
import 'record_details.dart';

class ActivityDashboardScreen extends StatefulWidget {
  const ActivityDashboardScreen({
    super.key,
    this.service = const NativeDesktopService(),
  });
  final NativeDesktopService service;
  @override
  State<ActivityDashboardScreen> createState() =>
      _ActivityDashboardScreenState();
}

enum _Page {
  overview('Overview', Icons.space_dashboard_outlined),
  activity('Activity', Icons.format_list_bulleted),
  services('Destinations', Icons.hub_outlined),
  apps('Applications', Icons.apps),
  flags('Flags & sources', Icons.outlined_flag);

  const _Page(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _ActivityDashboardScreenState extends State<ActivityDashboardScreen>
    with WidgetsBindingObserver {
  late final ActivityController _controller;
  final _search = TextEditingController();
  final _pattern = TextEditingController();
  final _name = TextEditingController();
  _Page _page = _Page.overview;
  bool _byService = true;
  String? _category;
  String _flagCategory = 'User-defined';
  String? _mode;
  int _shown = 60;
  RecordFilter _filter = RecordFilter.all;
  int _activityVisit = 0;
  int _flagVisit = 0;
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
    _pattern.dispose();
    _name.dispose();
    super.dispose();
  }

  void _explore(
    RecordFilter filter, {
    String? label,
    bool Function(ObservedConnection)? where,
  }) {
    setState(() {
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
        child: Scaffold(
          body: Row(
            children: [
              if (wide) _sidebar(),
              Expanded(
                child: Column(
                  children: [
                    _toolbar(s),
                    if (_controller.readError ??
                            _controller.message ??
                            s?.lastError
                        case final error?)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        color: const Color(0xffffebce),
                        child: Text(error),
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
                      setState(() => _page = _Page.values[index]),
                  destinations: [
                    for (final p in _Page.values)
                      NavigationDestination(
                        icon: Icon(p.icon),
                        label: switch (p) {
                          _Page.flags => 'Flags',
                          _Page.apps => 'Apps',
                          _ => p.label,
                        },
                      ),
                  ],
                ),
        ),
      );
    },
  );

  Widget _sidebar() => Container(
    width: 192,
    color: const Color(0xff102f2b),
    padding: const EdgeInsets.fromLTRB(12, 26, 12, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 8),
          child: Row(
            children: [
              Icon(Icons.shield_outlined, color: mint, size: 31),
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
        for (final p in _Page.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Material(
              color: _page == p ? const Color(0xffd0eedc) : Colors.transparent,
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
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                title: Text(
                  p.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                onTap: () => setState(() => _page = p),
              ),
            ),
          ),
        const Spacer(),
        const Divider(color: Color(0xff3d5952)),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8, horizontal: 7),
          child: Row(
            children: [
              Icon(Icons.laptop_mac, color: mint, size: 16),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Local session memory',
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
    final selectedMode =
        _mode ??
        (s?.extensionBundled == true ? 'networkExtension' : 'nettopSnapshot');
    final canStop = s != null && (s.running || s.dnsBusy || s.dnsNeedsCleanup);
    final status = s == null
        ? 'Reading status…'
        : !s.running
        ? 'Stopped'
        : s.lastError != null
        ? 'Collector needs attention'
        : !s.hasSample
        ? 'Waiting for first sample…'
        : 'Collecting locally';
    return Material(
      color: Colors.white,
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: hairline)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Wrap(
          spacing: 14,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  size: 9,
                  color: status == 'Collecting locally'
                      ? const Color(0xff387957)
                      : muted,
                ),
                const SizedBox(width: 7),
                Text(
                  status,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isDense: true,
                value: s?.running == true ? s!.mode : selectedMode,
                items: const [
                  DropdownMenuItem(
                    value: 'nettopSnapshot',
                    child: Text('Live IP snapshots'),
                  ),
                  DropdownMenuItem(
                    value: 'networkExtension',
                    child: Text('Signed domain observer'),
                  ),
                ],
                onChanged:
                    _controller.busy || s?.dnsBusy == true || s?.running == true
                    ? null
                    : (v) => setState(() => _mode = v!),
              ),
            ),
            FilledButton.icon(
              onPressed:
                  _controller.busy ||
                      s == null ||
                      (!s.running &&
                          selectedMode == 'networkExtension' &&
                          !s.extensionBundled)
                  ? null
                  : canStop
                  ? _controller.stop
                  : () => _controller.start(selectedMode),
              icon: Icon(canStop ? Icons.pause : Icons.play_arrow, size: 18),
              label: Text(canStop ? 'Stop observation' : 'Start observation'),
            ),
            if (s?.dnsAvailable == true &&
                selectedMode == 'networkExtension' &&
                s?.running == false &&
                s?.dnsBusy == false)
              const Text(
                'Uses the Mac’s DNS proxy slot and forwards lookups to your existing resolver.',
              ),
            if (s?.dnsDeadline != null && _page != _Page.overview)
              TextButton(
                onPressed: _controller.stopDNSTrial,
                child: const Text('Turn off DNS test'),
              ),
            IconButton(
              onPressed: _controller.refresh,
              tooltip: 'Refresh observation status',
              icon: const Icon(Icons.refresh, size: 19),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(ObservationSnapshot s) {
    final children = switch (_page) {
      _Page.overview => _overview(s, SessionInsights(s.connections)),
      _Page.activity => _activity(s),
      _Page.apps => _applications(s),
      _Page.services => _destinations(s, SessionInsights(s.connections)),
      _Page.flags => _sources(s),
    };
    return ListView.builder(
      key: PageStorageKey((
        _page,
        _page == _Page.activity
            ? _activityVisit
            : _page == _Page.flags
            ? _flagVisit
            : 0,
      )),
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
      itemCount: children.length,
      itemBuilder: (_, i) => children[i],
    );
  }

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

  List<Widget> _overview(ObservationSnapshot s, SessionInsights insights) {
    final records = s.connections;
    final groups = ranked(insights.services, (k) => k.name);
    final measured = s.hasSample || records.isNotEmpty;
    final last = s.lastSampleAt;
    return [
      _title(
        'Privacy overview',
        last == null
            ? 'Local network activity on this Mac'
            : 'Last sample at ${clockLabel(last, seconds: true)} · Local time',
      ),
      Wrap(
        spacing: 10,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            s.dnsDeadline == null
                ? Icons.visibility_outlined
                : Icons.shield_outlined,
            color: muted,
            size: 19,
          ),
          Text(
            s.dnsDeadline == null
                ? 'Blocking off · Observation only'
                : s.dnsReady
                ? 'DNS blocking test active'
                : 'Waiting for DNS provider',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (s.dnsAvailable && s.dnsDeadline == null)
            OutlinedButton(
              onPressed: _controller.busy || s.dnsBusy
                  ? null
                  : _confirmDNSTrial,
              child: const Text('Test DNS blocking'),
            ),
          if (s.dnsDeadline != null)
            TextButton(
              onPressed: _controller.stopDNSTrial,
              child: const Text('Turn off DNS test'),
            ),
        ],
      ),
      if (s.dnsAvailable &&
          !['', 'DNS test is off.', 'DNS is off.'].contains(s.dnsStatus))
        Text(s.dnsStatus),
      if (s.dnsDeadline case final end?)
        Text('Test ends at ${clockLabel(end, seconds: true)}'),
      const SizedBox(height: 12),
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
          final coverage = _categoriesPanel(s);
          final services = InsightPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Top matched services',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                if (groups.isEmpty)
                  Text(
                    s.hasSample
                        ? 'No retained record matches a service label.'
                        : 'Matched services appear here during observation.',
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
                child: Text(
                  'Apps appear here when an observed record is flagged or blocked.',
                ),
              ),
            for (final app in ranked(
              insights.flaggedOrBlockedApps,
              (key) => key,
            ).take(5))
              ListTile(
                title: Text(app.value.first.processLabel),
                trailing: Text('${app.value.length}'),
                onTap: _openApplications,
              ),
          ],
        ),
      ),
      _heading('Recently flagged'),
      if (s.flagged.isEmpty)
        const Text('Flag matches appear here as activity is observed.'),
      for (final row in s.flagged.take(4)) _connectionTile(row),
    ];
  }

  Widget _categoriesPanel(ObservationSnapshot s) {
    final measured = s.hasSample || s.connections.isNotEmpty;
    return InsightPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Activity by category',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const Text(
            'Share of retained records with a matching flag.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          for (final category in categories)
            Builder(
              builder: (context) {
                final hasRules = s.rules.any(
                  (rule) => rule.category == category,
                );
                final count = s.connections
                    .where((r) => r.flags.any((f) => f.category == category))
                    .length;
                final label = category == 'User-defined'
                    ? 'Personal / uncategorized'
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
                            value: s.connections.isEmpty
                                ? 0
                                : count / s.connections.length,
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
    final hosts = ranked(insights.destinations, (k) => k);
    final knownCategories = {...categories, ...s.rules.map((r) => r.category)};
    return [
      _title(
        'Destinations',
        'Explore the domains and IPs contacted by apps. The originating browser tab or website is unavailable.',
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('By service')),
            ButtonSegment(value: false, label: Text('By domain or IP')),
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
        _heading('Matched services'),
        if (groups.isEmpty)
          InsightPanel(
            child: Text(
              _category != null && !s.rules.any((r) => r.category == _category)
                  ? 'No ${_category!.toLowerCase()} rules in your catalog yet. You can label a destination in Flags & sources.'
                  : 'No retained records match this selection.',
            ),
          ),
        for (final group in groups)
          _serviceTile(group, groups.first.value.length),
      ] else ...[
        _heading('Observed domains and IP addresses'),
        if (hosts.isEmpty)
          const InsightPanel(
            child: Text(
              'Destinations appear here when the collector sees activity.',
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

  List<Widget> _applications(ObservationSnapshot s) {
    final apps = ranked(s.applications, (k) => k);
    return [
      _title(
        'Applications',
        'Choose an app or helper to see its DNS lookups, connections and matched services.',
      ),
      if (apps.isEmpty)
        const InsightPanel(
          child: Text('Start observation to see app activity.'),
        ),
      for (final app in apps)
        RankedRecordTile(
          title: app.value.first.processLabel,
          subtitle:
              '${app.value.map((r) => r.destination).toSet().length} destinations · ${app.value.where((r) => r.isFlagged).length} flagged · ${app.value.where((r) => r.blocked).length} blocked',
          count: app.value.length,
          maxCount: apps.first.value.length,
          icon: Icons.apps,
          onTap: () => _explore(
            RecordFilter.all,
            label: app.value.first.processLabel,
            where: (r) => r.applicationKey == app.key,
          ),
        ),
    ];
  }

  List<Widget> _activity(ObservationSnapshot s) {
    final query = _search.text.trim().toLowerCase();
    final rows = s.connections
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
    final topPairs = ranked(pairs, (k) => '${k.app} ${k.host}').take(4);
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
        'Inspect a record to see the process, destination, evidence and firewall decision.',
      ),
      TextField(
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
        onChanged: (_) => setState(() => _shown = 60),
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
                    '${group.value.where((r) => r.isDNS).length} DNS lookups · ${group.value.where((r) => !r.isDNS).length} connections',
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
            label: Text('${pair.app} → ${pair.host}'),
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
            child: const Text('Clear session history'),
          ),
        ],
      ),
      if (visible.isEmpty)
        InsightPanel(
          child: Text(
            s.connections.isEmpty
                ? 'No retained records. Start observation or run a DNS test on Overview.'
                : 'No records match these filters. Try All records or clear your search.',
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
      'Choose which destinations to highlight. Personal flags apply to existing and future records on this Mac.',
    ),
    InsightPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Add a local flag',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pattern,
            maxLength: 253,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Domain or IP address',
              hintText: 'example.com',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: 'Display label',
              hintText: 'Name this destination',
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _flagCategory,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              for (final category in categories)
                DropdownMenuItem(value: category, child: Text(category)),
            ],
            onChanged: (v) => setState(() => _flagCategory = v!),
          ),
          const SizedBox(height: 10),
          const Text(
            'A domain flag includes subdomains. Personal flags highlight matches for review. Blocking is controlled by the DNS test.',
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _controller.busy ? null : _saveFlag,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Save flag locally'),
            ),
          ),
        ],
      ),
    ),
    _heading('Your flags'),
    if (!s.rules.any((f) => f.isUserRule))
      const Text('Your saved labels will appear here.'),
    for (final f in s.rules.where((f) => f.isUserRule)) _ruleTile(f),
    _heading('Built-in rules'),
    Text(
      'Catalog ${s.catalogVersion} · ${s.rules.where((f) => !f.isUserRule).length} rules. Expand a rule to inspect its evidence.',
    ),
    for (final f in s.rules.where((f) => !f.isUserRule)) _ruleTile(f),
    _heading('Connection observer'),
    Text(s.installationStatus),
    const Text(
      'Approve the observer to collect hostnames supplied by macOS or visible in a TLS handshake.',
    ),
    Wrap(
      spacing: 8,
      children: [
        OutlinedButton(
          onPressed: _controller.busy || !s.extensionBundled
              ? null
              : _controller.activate,
          child: const Text('Request macOS observer approval'),
        ),
        TextButton(
          onPressed: _controller.busy || !s.extensionBundled
              ? null
              : _controller.disableObserver,
          child: const Text('Disable our observer configuration'),
        ),
      ],
    ),
  ];

  Future<void> _saveFlag() async {
    final label = _name.text.trim(), pattern = _pattern.text.trim();
    if (label.isEmpty || pattern.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a domain or IP and a display label.'),
        ),
      );
      return;
    }
    await _controller.addFlag(pattern, label, category: _flagCategory);
    if (!mounted || _controller.message != null) return;
    _pattern.clear();
    _name.clear();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Saved $label for $pattern.')));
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
          '${row.processLabel} · ${clockLabel(row.lastSeen, seconds: true)}\n${row.state}${names.isEmpty ? '' : ' · $names'}',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _details(row),
      ),
    );
  }

  Future<void> _details(ObservedConnection row) async {
    if (await showRecordDetails(context, row) != true || !mounted) return;
    setState(() {
      _flagVisit++;
      _page = _Page.flags;
      _pattern.text = row.destination;
      _name.clear();
      _flagCategory = 'User-defined';
    });
  }

  Future<void> _confirmDNSTrial() async {
    final start = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Test DNS blocking for two minutes?'),
        content: const SingleChildScrollView(
          child: Text(
            'This changes DNS handling across this Mac. Ordinary DNS goes to its original resolver. The app checks example.com before and during the test. Five built-in analytics hosts and blocked.privacy-firewall.test receive a local refusal. If enabled, the connection observer also blocks these hosts on ports 80 and 443 when the hostname is visible. Your personal flags stay informational.\n\n'
            'macOS can switch off another active DNS proxy. If you rely on one, cancel this test. If lookups stop working, choose Turn off DNS test or disable Privacy Firewall DNS in System Settings → Network → VPN & Filters.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start two-minute test'),
          ),
        ],
      ),
    );
    if (start == true) await _controller.startDNSTrial();
  }

  Future<void> _confirmClear() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear this session’s activity?'),
        content: const Text(
          'Memory-only records will be removed. If observation continues, currently open connections can appear again in the next IP snapshot. Your flag rules are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear session'),
          ),
        ],
      ),
    );
    if (clear == true) await _controller.clear();
  }
}
