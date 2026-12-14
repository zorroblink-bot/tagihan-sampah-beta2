import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

const int tarif = 21000;
const int fee = 2500;
const String securityPin = 'admin123';
const months = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
];
const Map<String, String> dusunNames = {
  'kepundungan': 'Dusun Kepundungan',
  'sumberjo': 'Dusun Sumberjo',
  'pekulo': 'Dusun Pekulo',
};
const Map<String, List<String>> dusunRws = {
  'kepundungan': ['RW 01', 'RW 02'],
  'sumberjo': ['RW 01', 'RW 02', 'RW 03', 'RW 04'],
  'pekulo': ['RW 01', 'RW 02', 'RW 03', 'RW 04'],
};

String periodKey(int year, int month) =>
    '$year-${month.toString().padLeft(2, '0')}';

String periodLabel(String key) {
  final p = key.split('-');
  if (p.length < 2) return key;
  final m = int.tryParse(p[1]) ?? 1;
  return '${months[(m - 1).clamp(0, 11)]} ${p[0]}';
}

String shortPeriodLabel(String key) {
  final p = key.split('-');
  if (p.length < 2) return key;
  final m = int.tryParse(p[1]) ?? 1;
  return '${months[(m - 1).clamp(0, 11)].substring(0, 3)} ${p[0]}';
}

String rupiah(num value) {
  final s = value.round().toString();
  return 'Rp ${s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';
}

String formatDateTimeId(String iso) {
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '-';
  final d = dt.day.toString().padLeft(2, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final h = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  return '$d-$m-${dt.year} $h:$min';
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const IuranApp());
}

class IuranApp extends StatelessWidget {
  const IuranApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Penagihan Iuran Sampah',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff047857)),
          scaffoldBackgroundColor: const Color(0xfff1f5f9),
          visualDensity: VisualDensity.standard,
          textTheme: const TextTheme(
            bodyLarge: TextStyle(fontSize: 15, height: 1.35),
            bodyMedium: TextStyle(fontSize: 14, height: 1.35),
            bodySmall: TextStyle(fontSize: 12, height: 1.35),
            titleMedium: TextStyle(
                fontSize: 16, height: 1.3, fontWeight: FontWeight.w600),
          ),
          checkboxTheme: const CheckboxThemeData(
            materialTapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
          ),
          listTileTheme: const ListTileThemeData(
            dense: false,
            minVerticalPadding: 8,
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          ),
          appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xff065f46),
              foregroundColor: Colors.white),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xfff8fafc),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        home: const AppHome(),
      );
}

class AppHome extends StatefulWidget {
  const AppHome({super.key});
  @override
  State<AppHome> createState() => _AppHomeState();
}

class _AppHomeState extends State<AppHome> {
  SharedPreferences? prefs;
  List<Map<String, dynamic>> customers = [];
  Map<String, dynamic> ledger = {};
  Map<String, dynamic> stopped = {};
  Map<String, dynamic> customMembers = {};
  Map<String, dynamic> customerEdits = {};
  Map<String, dynamic> deletedCustomers = {};
  String username = 'petugas',
      password = '123456',
      officer = 'Petugas Lapangan';
  String dusun = 'kepundungan';
  List<String> rwList = [];
  bool configured = false, loading = true;
  int billingStartYear = DateTime.now().year;
  int billingStart = 0; // 0-indexed month (0 = Januari)
  int year = DateTime.now().year, month = DateTime.now().month;
  int tab = 0;
  String search = '';
  String statusFilter = 'all'; // all, unpaid, paid, arrears, stopped
  String rtFilter = 'ALL';
  String arrearsSearch = '';
  String get devicePeriodKey =>
      periodKey(DateTime.now().year, DateTime.now().month);
  final searchCtl = TextEditingController();
  final arrearsSearchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    searchCtl.dispose();
    arrearsSearchCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    prefs = await SharedPreferences.getInstance();
    final raw = await rootBundle.loadString('assets/customers.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = <Map<String, dynamic>>[];
    final seenIds = <String>{};

    decoded.forEach((key, value) {
      for (final item in (value as List)) {
        final map = Map<String, dynamic>.from(item);
        String id = map['id'].toString();
        if (seenIds.contains(id)) {
          id = '$id-${map['dusun'].toString().substring(0, 3).toUpperCase()}';
          map['id'] = id;
        }
        seenIds.add(id);
        list.add({...map, 'storageKey': key});
      }
    });

    customers = list;
    ledger = _readMap('ledger');
    stopped = _readMap('stopped');
    customMembers = _readMap('custom');
    customerEdits = _readMap('customerEdits');
    deletedCustomers = _readMap('deletedCustomers');
    configured = prefs!.getBool('configured') ?? false;
    username = prefs!.getString('username') ?? 'petugas';
    password = prefs!.getString('password') ?? '123456';
    officer = prefs!.getString('officer') ?? 'Petugas Lapangan';
    dusun = prefs!.getString('dusun') ?? 'kepundungan';
    rwList = prefs!.getStringList('rws') ?? [];
    billingStartYear = prefs!.getInt('billingStartYear') ?? DateTime.now().year;
    billingStart = prefs!.getInt('billingStart') ?? 0;
    if (mounted) setState(() => loading = false);
  }

  Map<String, dynamic> _readMap(String key) {
    try {
      return Map<String, dynamic>.from(
          jsonDecode(prefs?.getString(key) ?? '{}'));
    } catch (_) {
      return {};
    }
  }

  Future<void> _save() {
    return Future.wait([
      prefs!.setString('ledger', jsonEncode(ledger)),
      prefs!.setString('stopped', jsonEncode(stopped)),
      prefs!.setString('custom', jsonEncode(customMembers)),
      prefs!.setString('customerEdits', jsonEncode(customerEdits)),
      prefs!.setString('deletedCustomers', jsonEncode(deletedCustomers)),
    ]).then((_) {});
  }

  String get billingStartKey => periodKey(billingStartYear, billingStart + 1);

  List<Map<String, dynamic>> get areaCustomers {
    final all = [
      ...customers,
      ...customMembers.values
          .expand((e) => (e as List).cast<Map<String, dynamic>>())
    ];
    return all.map((c) {
      final id = c['id'].toString();
      return <String, dynamic>{...c, ...Map<String, dynamic>.from(customerEdits[id] ?? {})};
    }).where((c) {
      final id = c['id'].toString();
      final key = c['storageKey'] ?? '${c['dusun']}_${c['rw']}';
      return deletedCustomers[id] != true &&
          key.toString().startsWith('${dusun}_') && rwList.contains(c['rw']);
    }).toList();
  }

  List<String> get availableRts {
    final set = <String>{};
    for (final c in areaCustomers) {
      final rt = c['rt']?.toString().trim() ?? '';
      if (rt.isNotEmpty) set.add(rt);
    }
    final list = set.toList()..sort();
    return list;
  }

  /// Pelanggan setelah filter RT & pencarian teks (dipakai untuk hitung badge status)
  List<Map<String, dynamic>> get baseFilteredCustomers {
    final q = search.toLowerCase();
    return areaCustomers.where((c) {
      if (rtFilter != 'ALL' && c['rt']?.toString() != rtFilter) return false;
      return q.isEmpty ||
          '${c['name']} ${c['id']} ${c['rt']}'.toLowerCase().contains(q);
    }).toList();
  }

  /// Pelanggan setelah filter RT, pencarian teks, DAN filter status
  List<Map<String, dynamic>> get visibleCustomers {
    final currentFilterKey = periodKey(year, month);
    return baseFilteredCustomers.where((c) {
      final stoppedNow = isStoppedFor(c);
      final paid = isPaid(c);
      final arrears = arrearsFor(c);
      switch (statusFilter) {
        case 'unpaid':
          return !stoppedNow && !isBeforeStart(currentFilterKey) && !paid;
        case 'paid':
          return !stoppedNow && paid;
        case 'arrears':
          return !stoppedNow && arrears.isNotEmpty;
        case 'stopped':
          return stoppedNow;
        default:
          return true;
      }
    }).toList();
  }

  Map<String, dynamic> records(String id) =>
      Map<String, dynamic>.from(ledger[id] ?? {});

  Map<String, dynamic>? record(String id, String key) {
    final r = records(id)[key];
    return r == null ? null : Map<String, dynamic>.from(r);
  }

  bool hasAnyPayment(String id) =>
      records(id).values.any((v) => v is Map && v['paid'] == true);

  bool isStoppedAt(Map<String, dynamic> c, String targetKey) {
    final info = stopped[c['id']];
    return info != null &&
        targetKey.compareTo(info['stoppedFrom'].toString()) >= 0;
  }

  bool isStoppedFor(Map<String, dynamic> c) =>
      isStoppedAt(c, periodKey(year, month));

  /// Daftar periode tunggakan lintas tahun sebelum periode acuan (default: periode filter aktif)
  List<String> arrearsFor(Map<String, dynamic> c, {String? upToExclusiveKey}) {
    final limitKey = upToExclusiveKey ?? periodKey(year, month);
    final result = <String>[];
    final rec = records(c['id'].toString());
    final stopInfo = stopped[c['id']];

    int y = billingStartYear;
    int m = billingStart + 1;
    while (periodKey(y, m).compareTo(limitKey) < 0) {
      final key = periodKey(y, m);
      if (stopInfo != null &&
          key.compareTo(stopInfo['stoppedFrom'].toString()) >= 0) {
        break;
      }
      if (rec[key]?['paid'] != true) {
        result.add(key);
      }
      m++;
      if (m > 12) {
        m = 1;
        y++;
      }
    }
    return result;
  }

  bool isPaid(Map<String, dynamic> c) =>
      record(c['id'].toString(), periodKey(year, month))?['paid'] == true;

  bool isBeforeStart(String key) => key.compareTo(billingStartKey) < 0;

  int get activeCount =>
      baseFilteredCustomers.where((c) => !isStoppedFor(c)).length;

  int get paidCount =>
      baseFilteredCustomers.where((c) => !isStoppedFor(c) && isPaid(c)).length;

  int get unpaidCount => baseFilteredCustomers
      .where((c) =>
          !isStoppedFor(c) &&
          !isBeforeStart(periodKey(year, month)) &&
          !isPaid(c))
      .length;

  int get arrearsCustomerCount => baseFilteredCustomers
      .where((c) => !isStoppedFor(c) && arrearsFor(c).isNotEmpty)
      .length;

  int get stoppedCustomerCount =>
      baseFilteredCustomers.where((c) => isStoppedFor(c)).length;

  int get totalArrears =>
      areaCustomers.fold(0, (sum, c) => sum + arrearsFor(c).length * tarif);

  void toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _configure(String name, String user, String pass, String area,
      List<String> rws) async {
    if (name.trim().isEmpty ||
        user.trim().isEmpty ||
        pass.isEmpty ||
        rws.isEmpty) {
      toast('Lengkapi data petugas dan pilih minimal satu RW.');
      return;
    }
    setState(() {
      officer = name.trim();
      username = user.trim();
      password = pass;
      dusun = area;
      rwList = rws;
      rtFilter = 'ALL';
      configured = true;
    });
    await prefs!.setBool('configured', true);
    await prefs!.setString('officer', officer);
    await prefs!.setString('username', username);
    await prefs!.setString('password', password);
    await prefs!.setString('dusun', dusun);
    await prefs!.setStringList('rws', rwList);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!configured) return SetupPage(onSave: _configure);
    if (prefs!.getBool('loggedIn') != true) {
      return LoginPage(
          onLogin: (u, p) async {
            if (u == username && p == password) {
              await prefs!.setBool('loggedIn', true);
              setState(() {});
            } else {
              toast('Username atau kata sandi tidak sesuai.');
            }
          },
          onReset: _resetDevice);
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Row(children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.asset('assets/app_logo.png', width: 42, height: 42)),
          const SizedBox(width: 10),
          const Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('BUMDes Pundung Wangi',
                    style: TextStyle(
                        fontSize: 11,
                        color: Color(0xffffd54f),
                        fontWeight: FontWeight.bold)),
                Text('Unit Layanan Sampah',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              ]))
        ]),
        actions: [
          IconButton(
              tooltip: 'Keluar',
              onPressed: () async {
                await prefs!.setBool('loggedIn', false);
                setState(() {});
              },
              icon: const Icon(Icons.logout))
        ],
      ),
      body: IndexedStack(
          index: tab,
          children: [_customersTab(), _arrearsTab(), _recapTab(), _settingsTab()]),
      bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (v) => setState(() => tab = v),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.people_alt_outlined),
                selectedIcon: Icon(Icons.people),
                label: 'Tagihan'),
            NavigationDestination(
                icon: Icon(Icons.warning_amber_outlined),
                selectedIcon: Icon(Icons.warning_amber),
                label: 'Piutang'),
            NavigationDestination(
                icon: Icon(Icons.assessment_outlined),
                selectedIcon: Icon(Icons.assessment),
                label: 'Rekap'),
            NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: 'Pengaturan'),
          ]),
    );
  }

  Widget _customersTab() {
    final currentFilterKey = periodKey(year, month);
    final rts = availableRts;
    final activeRt = rts.contains(rtFilter) ? rtFilter : 'ALL';

    return Column(children: [
      Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          color: const Color(0xff065f46),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${dusunNames[dusun]} - ${rwList.join(', ')}',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
            Text('Petugas: $officer',
                style:
                    const TextStyle(color: Color(0xffd1fae5), fontSize: 12)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _periodDropdown()),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Impor pelanggan CSV',
                onPressed: _importCustomersCsv,
                icon: const Icon(Icons.file_upload_outlined),
              ),
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                  onPressed: _addCustomer,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Tambah'))
            ])
          ])),
      // Baris Pencarian + Filter RT
      Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                  controller: searchCtl,
                  onChanged: (v) => setState(() => search = v),
                  decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: search.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                searchCtl.clear();
                                setState(() => search = '');
                              },
                            )
                          : null,
                      hintText: 'Cari nama atau ID...',
                      isDense: true)),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 105,
              child: DropdownButtonFormField<String>(
                initialValue: activeRt,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'RT',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                items: [
                  const DropdownMenuItem(value: 'ALL', child: Text('Semua')),
                  ...rts.map((r) => DropdownMenuItem(value: r, child: Text(r))),
                ],
                onChanged: (v) => setState(() => rtFilter = v ?? 'ALL'),
              ),
            ),
          ])),
      // Baris Filter Status (Horizontal Chip)
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          children: [
            _filterChip('all', 'Semua (${baseFilteredCustomers.length})',
                const Color(0xff047857)),
            const SizedBox(width: 6),
            _filterChip('unpaid', 'Belum Bayar ($unpaidCount)', Colors.red),
            const SizedBox(width: 6),
            _filterChip('paid', 'Lunas ($paidCount)', Colors.green.shade700),
            const SizedBox(width: 6),
            _filterChip('arrears', 'Menunggak ($arrearsCustomerCount)',
                Colors.deepOrange),
            if (stoppedCustomerCount > 0) ...[
              const SizedBox(width: 6),
              _filterChip('stopped', 'Nonaktif ($stoppedCustomerCount)',
                  Colors.grey.shade700),
            ],
          ],
        ),
      ),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _stat('Pelanggan', '$activeCount', Colors.blue),
            _stat('Sudah lunas', '$paidCount', Colors.green),
            _stat('Belum bayar', '$unpaidCount', Colors.red)
          ])),
      Expanded(
          child: visibleCustomers.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Tidak ada pelanggan pada filter ini.'),
                      if (statusFilter != 'all' ||
                          rtFilter != 'ALL' ||
                          search.isNotEmpty)
                        TextButton.icon(
                          onPressed: () {
                            searchCtl.clear();
                            setState(() {
                              search = '';
                              statusFilter = 'all';
                              rtFilter = 'ALL';
                            });
                          },
                          icon: const Icon(Icons.filter_alt_off),
                          label: const Text('Reset Filter'),
                        ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: visibleCustomers.length,
                  itemBuilder: (ctx, i) {
                    final c = visibleCustomers[i];
                    final stoppedNow = isStoppedFor(c);
                    final paid = isPaid(c);
                    final arrears = arrearsFor(c);
                    final hasHistory = hasAnyPayment(c['id'].toString());
                    return Card(
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(children: [
                              CircleAvatar(
                                  backgroundColor: stoppedNow
                                      ? Colors.grey.shade200
                                      : paid
                                          ? Colors.green.shade50
                                          : Colors.orange.shade50,
                                  child: Icon(
                                      stoppedNow
                                          ? Icons.pause_circle
                                          : paid
                                              ? Icons.check_circle
                                              : Icons.receipt_long,
                                      color: stoppedNow
                                          ? Colors.grey
                                          : paid
                                              ? Colors.green
                                              : Colors.orange)),
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(c['name'].toString(),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    Text(
                                        '${c['id']} - ${c['rw']} / ${c['rt']}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.black54)),
                                    if ((c['alamat'] ?? c['address'] ?? '').toString().trim().isNotEmpty)
                                      Text((c['alamat'] ?? c['address']).toString(), style: const TextStyle(fontSize: 11, color: Colors.black54)),
                                    const SizedBox(height: 4),
                                    Wrap(spacing: 5, runSpacing: 4, children: [
                                      _pill(
                                          stoppedNow
                                              ? 'NONAKTIF'
                                              : paid
                                                  ? 'LUNAS'
                                                  : isBeforeStart(
                                                          currentFilterKey)
                                                      ? 'BELUM MULAI'
                                                      : 'BELUM BAYAR',
                                          stoppedNow
                                              ? Colors.grey
                                              : paid
                                                  ? Colors.green
                                                  : Colors.red),
                                      if (!stoppedNow && arrears.isNotEmpty)
                                        _pill(
                                            'Tunggakan ${arrears.length} bln',
                                            Colors.deepOrange)
                                    ])
                                  ])),
                              PopupMenuButton<String>(
                                tooltip: 'Kelola pelanggan',
                                onSelected: (action) {
                                  if (action == 'edit') _editCustomer(c);
                                  if (action == 'delete') _deleteCustomer(c);
                                  if (action == 'stop') _setCustomerStatus(c, true);
                                  if (action == 'activate') _setCustomerStatus(c, false);
                                },
                                itemBuilder: (context) => [
                                  const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit), title: Text('Edit data'))),
                                  PopupMenuItem(value: stoppedNow ? 'activate' : 'stop', child: ListTile(leading: Icon(stoppedNow ? Icons.play_circle_outline : Icons.pause_circle_outline), title: Text(stoppedNow ? 'Aktifkan layanan' : 'Nonaktifkan layanan'))),
                                  const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: Colors.red), title: Text('Hapus pelanggan'))),
                                ],
                              ),
                              if (!stoppedNow)
                                Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                          visualDensity:
                                              VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                              minWidth: 40, minHeight: 40),
                                          padding: EdgeInsets.zero,
                                          onPressed: () => _paymentDialog(c,
                                              initialSelectedKey:
                                                  currentFilterKey),
                                          icon: const Icon(Icons.payments,
                                              color: Color(0xff047857)),
                                          tooltip: 'Bayar bulan'),
                                      if (hasHistory)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 36,
                                                        minHeight: 36),
                                                padding: EdgeInsets.zero,
                                                onPressed: () =>
                                                    _openReceiptPicker(c,
                                                        preferredKey:
                                                            currentFilterKey),
                                                icon: const Icon(Icons.receipt,
                                                    size: 20,
                                                    color: Color(0xff0369a1)),
                                                tooltip: 'Lihat Kwitansi'),
                                            IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 36,
                                                        minHeight: 36),
                                                padding: EdgeInsets.zero,
                                                onPressed: () =>
                                                    _cancelPayment(c),
                                                icon: const Icon(
                                                    Icons.edit_note,
                                                    size: 20,
                                                    color: Colors.orange),
                                                tooltip:
                                                    'Batalkan pembayaran'),
                                          ],
                                        ),
                                    ])
                            ])));
                  }))
    ]);
  }

  Widget _filterChip(String value, String label, Color color) {
    final selected = statusFilter == value;
    return FilterChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          color: selected ? Colors.white : Colors.black87,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      selectedColor: color,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? color : Colors.grey.shade300),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      onSelected: (_) => setState(() => statusFilter = value),
    );
  }

  /// Tab Khusus Piutang / Tunggakan Pelanggan
  Widget _arrearsTab() {
    final q = arrearsSearch.toLowerCase();
    final debtors = <Map<String, dynamic>>[];
    int totalPiutangNominal = 0;
    int totalPiutangMonths = 0;

    for (final c in areaCustomers) {
      if (isStoppedFor(c)) continue;
      final list = arrearsFor(c);
      if (list.isEmpty) continue;
      totalPiutangMonths += list.length;
      totalPiutangNominal += list.length * tarif;
      if (q.isEmpty ||
          '${c['name']} ${c['id']} ${c['rt']}'.toLowerCase().contains(q)) {
        debtors.add({...c, 'arrearsList': list});
      }
    }

    debtors.sort((a, b) => (b['arrearsList'] as List)
        .length
        .compareTo((a['arrearsList'] as List).length));

    return Column(children: [
      Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          color: const Color(0xff9a3412),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Daftar Piutang / Tunggakan Pelanggan',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16)),
            Text(
                '${dusunNames[dusun]} - ${rwList.join(', ')} (s/d sebelum ${months[month - 1]} $year)',
                style: const TextStyle(color: Color(0xffffedd5), fontSize: 12)),
            const SizedBox(height: 10),
            Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .2),
                    borderRadius: BorderRadius.circular(10)),
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                          '${debtors.length} pelanggan ($totalPiutangMonths bln)',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                      Text(rupiah(totalPiutangNominal),
                          style: const TextStyle(
                              color: Color(0xfffde047),
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                    ]))
          ])),
      Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: TextField(
              controller: arrearsSearchCtl,
              onChanged: (v) => setState(() => arrearsSearch = v),
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: arrearsSearch.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            arrearsSearchCtl.clear();
                            setState(() => arrearsSearch = '');
                          },
                        )
                      : null,
                  hintText: 'Cari pelanggan menunggak...',
                  isDense: true))),
      Expanded(
          child: debtors.isEmpty
              ? const Center(
                  child: Text('Tidak ada data piutang / tunggakan.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: debtors.length,
                  itemBuilder: (ctx, i) {
                    final c = debtors[i];
                    final list = (c['arrearsList'] as List).cast<String>();
                    final nominal = list.length * tarif;
                    return Card(
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(children: [
                              CircleAvatar(
                                  backgroundColor: Colors.deepOrange.shade50,
                                  child: Text('${list.length}',
                                      style: const TextStyle(
                                          color: Colors.deepOrange,
                                          fontWeight: FontWeight.bold))),
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(c['name'].toString(),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    Text(
                                        '${c['id']} - ${c['rw']} / ${c['rt']}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.black54)),
                                    if ((c['alamat'] ?? c['address'] ?? '').toString().trim().isNotEmpty)
                                      Text((c['alamat'] ?? c['address']).toString(), style: const TextStyle(fontSize: 11, color: Colors.black54)),
                                    const SizedBox(height: 4),
                                    Text(
                                        'Tunggakan: ${list.map(shortPeriodLabel).join(', ')}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.deepOrange,
                                            fontWeight: FontWeight.w600)),
                                    Text('Total: ${rupiah(nominal)}',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold)),
                                  ])),
                              FilledButton.tonalIcon(
                                  onPressed: () => _paymentDialog(c,
                                      arrearsOnly: true,
                                      presetKeys: list.toSet()),
                                  icon: const Icon(Icons.payments, size: 18),
                                  label: const Text('Bayar'))
                            ])));
                  }))
    ]);
  }

  Widget _periodDropdown() => Row(children: [
        Expanded(
            child: DropdownButtonFormField<int>(
                initialValue: month,
                dropdownColor: Colors.white,
                decoration: const InputDecoration(
                    labelText: 'Bulan',
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true),
                items: List.generate(
                    12,
                    (i) => DropdownMenuItem(
                        value: i + 1, child: Text(months[i]))),
                onChanged: (v) => setState(() => month = v ?? month))),
        const SizedBox(width: 8),
        SizedBox(
            width: 100,
            child: DropdownButtonFormField<int>(
                initialValue: year,
                decoration: const InputDecoration(
                    labelText: 'Tahun',
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true),
                items: List.generate(7, (i) => DateTime.now().year - 3 + i)
                    .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
                    .toList(),
                onChanged: (v) => setState(() => year = v ?? year))),
      ]);

  Widget _stat(String label, String value, Color color) => Expanded(
      child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
          decoration: BoxDecoration(
              color: color.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Text(value,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 18, color: color)),
            const SizedBox(height: 2),
            Text(label,
                textAlign: TextAlign.center,
                softWrap: true,
                maxLines: 2,
                style: const TextStyle(fontSize: 11, height: 1.2))
          ])));

  Widget _pill(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
          color: color.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(20)),
      child: Text(text,
          softWrap: true,
          style: TextStyle(
              color: color,
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.bold)));

  /// Pemilih bulan lintas tahun di dalam modal picker
  Future<Set<String>?> _openMultiPeriodPicker({
    required BuildContext context,
    required String customerName,
    required Map<String, dynamic> rec,
    required dynamic stopInfo,
    required Set<String> initialSelected,
    required int initialYear,
    bool arrearsOnly = false,
  }) async {
    int pickerYear = initialYear;
    final tempSelected = Set<String>.from(initialSelected);
    final currentKey = devicePeriodKey;
    final minYear = billingStartYear;
    final maxYear = DateTime.now().year + 2;
    final yearsList =
        List.generate(maxYear - minYear + 1, (i) => minYear + i);

    return showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setPicker) {
          final availableInYear = <String>[];
          for (int m = 1; m <= 12; m++) {
            final key = periodKey(pickerYear, m);
            if (isBeforeStart(key)) continue;
            if (rec[key]?['paid'] == true) continue;
            if (stopInfo != null &&
                key.compareTo(stopInfo['stoppedFrom'].toString()) >= 0) {
              continue;
            }
            if (arrearsOnly && key.compareTo(periodKey(year, month)) >= 0) {
              continue;
            }
            availableInYear.add(key);
          }

          final sortedPreview = tempSelected.toList()..sort();

          return Padding(
            padding: EdgeInsets.fromLTRB(
                18, 4, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    arrearsOnly
                        ? 'Pilih Bulan Piutang - $customerName'
                        : 'Pilih Bulan & Tahun - $customerName',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: yearsList.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, idx) {
                      final y = yearsList[idx];
                      final countInY = tempSelected
                          .where((k) => k.startsWith('$y-'))
                          .length;
                      return ChoiceChip(
                        label: Text(countInY > 0 ? '$y ($countInY)' : '$y'),
                        selected: pickerYear == y,
                        onSelected: (_) => setPicker(() => pickerYear = y),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                if (availableInYear.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        arrearsOnly
                            ? 'Tidak ada tunggakan pada tahun $pickerYear.'
                            : 'Tidak ada bulan tagihan tersisa di tahun $pickerYear.',
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * .38),
                    child: GridView.builder(
                      shrinkWrap: true,
                      itemCount: availableInYear.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 2.15,
                      ),
                      itemBuilder: (_, idx) {
                        final key = availableInYear[idx];
                        final mIdx = int.parse(key.split('-')[1]) - 1;
                        final isSel = tempSelected.contains(key);
                        final isArr = key.compareTo(currentKey) < 0;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setPicker(() => isSel
                              ? tempSelected.remove(key)
                              : tempSelected.add(key)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xff047857)
                                  : isArr
                                      ? Colors.orange.shade50
                                      : const Color(0xfff8fafc),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xff047857)
                                    : isArr
                                        ? Colors.orange.shade300
                                        : Colors.grey.shade300,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  months[mIdx],
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        isSel ? Colors.white : Colors.black87,
                                  ),
                                ),
                                Text(
                                  isArr ? 'Piutang' : '$pickerYear',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: isSel
                                        ? Colors.white70
                                        : isArr
                                            ? Colors.deepOrange
                                            : Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 10),
                if (sortedPreview.isNotEmpty)
                  Text(
                    'Terpilih (${sortedPreview.length} bln): ${sortedPreview.map(shortPeriodLabel).join(', ')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xff047857),
                        fontWeight: FontWeight.w600),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, tempSelected),
                    icon: const Icon(Icons.check),
                    label: Text('GUNAKAN (${tempSelected.length} BULAN)'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Dialog Pembayaran & Pembayaran Piutang dengan Kotak Teks Ringkas + Kwitansi
  Future<void> _paymentDialog(
    Map<String, dynamic> c, {
    String? initialSelectedKey,
    bool arrearsOnly = false,
    Set<String>? presetKeys,
  }) async {
    String method = 'Tunai';
    final rec = records(c['id'].toString());
    final stopInfo = stopped[c['id']];
    final currentKey = devicePeriodKey;

    final selected = <String>{};
    if (presetKeys != null && presetKeys.isNotEmpty) {
      selected.addAll(presetKeys);
    } else if (initialSelectedKey != null &&
        !isBeforeStart(initialSelectedKey) &&
        rec[initialSelectedKey]?['paid'] != true &&
        (stopInfo == null ||
            initialSelectedKey.compareTo(stopInfo['stoppedFrom'].toString()) <
                0)) {
      selected.add(initialSelectedKey);
    }

    int defaultPickerYear = year;
    if (selected.isNotEmpty) {
      final firstSorted = (selected.toList()..sort()).first;
      defaultPickerYear = int.tryParse(firstSorted.split('-')[0]) ?? year;
    }

    await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(builder: (ctx, setModal) {
              final sortedKeys = selected.toList()..sort();
              final summaryText = sortedKeys.isEmpty
                  ? 'Ketuk untuk memilih bulan & tahun...'
                  : '${sortedKeys.length} bulan: ${sortedKeys.map(shortPeriodLabel).join(', ')}';

              return Padding(
                padding: EdgeInsets.fromLTRB(
                    18, 8, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(
                          arrearsOnly
                              ? 'Pembayaran Piutang - ${c['name']}'
                              : 'Pembayaran Iuran - ${c['name']}',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      Text('${c['id']} - ${c['rw']} / ${c['rt']}',
                          style: const TextStyle(
                              color: Colors.black54, fontSize: 12)),
                      const SizedBox(height: 14),
                      Text(
                          arrearsOnly
                              ? 'Bulan Piutang yang Dibayar'
                              : 'Bulan & Tahun Pembayaran',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final picked = await _openMultiPeriodPicker(
                            context: ctx,
                            customerName: c['name'].toString(),
                            rec: rec,
                            stopInfo: stopInfo,
                            initialSelected: selected,
                            initialYear: defaultPickerYear,
                            arrearsOnly: arrearsOnly,
                          );
                          if (picked != null) {
                            setModal(() {
                              selected
                                ..clear()
                                ..addAll(picked);
                              if (selected.isNotEmpty) {
                                final s = (selected.toList()..sort()).first;
                                defaultPickerYear =
                                    int.tryParse(s.split('-')[0]) ??
                                        defaultPickerYear;
                              }
                            });
                          }
                        },
                        child: InputDecorator(
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.calendar_month,
                                color: Color(0xff047857)),
                            suffixIcon: const Icon(Icons.arrow_drop_down),
                            filled: true,
                            fillColor: const Color(0xfff8fafc),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(
                            summaryText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: sortedKeys.isEmpty
                                  ? FontWeight.normal
                                  : FontWeight.w600,
                              color: sortedKeys.isEmpty
                                  ? Colors.black54
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text('Metode Pembayaran',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Wrap(
                          spacing: 8,
                          children: ['Tunai', 'QRIS / Transfer']
                              .map((v) => ChoiceChip(
                                  label: Text(v),
                                  selected: method == v,
                                  onSelected: (_) =>
                                      setModal(() => method = v)))
                              .toList()),
                      const SizedBox(height: 14),
                      Text('Jumlah bulan: ${selected.length}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('Total: ${rupiah(selected.length * tarif)}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 19,
                              color: Color(0xff047857))),
                      const SizedBox(height: 14),
                      SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                              onPressed: () async {
                                final keys = selected.toList()..sort();
                                if (keys.isEmpty) {
                                  toast('Pilih minimal satu bulan.');
                                  return;
                                }
                                final latest = records(c['id'].toString());
                                if (keys.any(
                                    (k) => latest[k]?['paid'] == true)) {
                                  toast(
                                      'Ada bulan yang sudah lunas. Muat ulang pilihan bulan.');
                                  Navigator.pop(ctx);
                                  return;
                                }
                                final now = DateTime.now().toIso8601String();
                                final group =
                                    'KWT-${DateTime.now().millisecondsSinceEpoch}';
                                for (final k in keys) {
                                  latest[k] = {
                                    'paid': true,
                                    'paidAt': now,
                                    'paidInPeriod': devicePeriodKey,
                                    'method': method,
                                    'paymentType':
                                        k.compareTo(currentKey) < 0
                                            ? 'arrears'
                                            : 'current',
                                    'paymentGroupId': group,
                                    'batchMonths': keys.length,
                                    'nominal': tarif
                                  };
                                }
                                ledger[c['id'].toString()] = latest;
                                await _save();
                                if (ctx.mounted) Navigator.pop(ctx);
                                setState(() {});
                                if (mounted) {
                                  await _showReceiptDialog(
                                    c: c,
                                    paidKeys: keys,
                                    method: method,
                                    paidAtIso: now,
                                    receiptNo: group,
                                  );
                                }
                              },
                              icon: const Icon(Icons.check),
                              label: const Text('SIMPAN PEMBAYARAN')))
                    ])),
              );
            }));
  }

  /// Memilih transaksi lunas pelanggan untuk dicetak / dibagikan kwitansinya
  Future<void> _openReceiptPicker(Map<String, dynamic> c,
      {String? preferredKey}) async {
    final rec = records(c['id'].toString());
    final paidEntries = rec.entries
        .where((e) => e.value is Map && e.value['paid'] == true)
        .toList()
      ..sort((a, b) => b.key.compareTo(a.key));

    if (paidEntries.isEmpty) {
      toast('Belum ada riwayat pembayaran untuk pelanggan ini.');
      return;
    }

    // Jika periode filter aktif lunas, langsung buka kwitansi untuk grup transaksi tersebut
    if (preferredKey != null && rec[preferredKey]?['paid'] == true) {
      final info = Map<String, dynamic>.from(rec[preferredKey]);
      final groupId = info['paymentGroupId']?.toString() ?? '';
      List<String> keys = [preferredKey];
      if (groupId.isNotEmpty) {
        keys = paidEntries
            .where((e) => e.value['paymentGroupId']?.toString() == groupId)
            .map((e) => e.key)
            .toList()
          ..sort();
      }
      await _showReceiptDialog(
        c: c,
        paidKeys: keys,
        method: info['method']?.toString() ?? 'Tunai',
        paidAtIso: info['paidAt']?.toString() ?? '',
        receiptNo: groupId.isNotEmpty
            ? groupId
            : 'KWT-${c['id']}-${preferredKey.replaceAll('-', '')}',
      );
      return;
    }

    String chosenKey = paidEntries.first.key;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Pilih Bulan Kwitansi'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pelanggan: ${c['name']}'),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: chosenKey,
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'Periode yang sudah lunas'),
                items: paidEntries
                    .map((e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(
                              '${periodLabel(e.key)} (${e.value['method'] ?? 'Tunai'})'),
                        ))
                    .toList(),
                onChanged: (v) => setD(() => chosenKey = v ?? chosenKey),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Tutup')),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                final info = Map<String, dynamic>.from(rec[chosenKey]);
                final groupId = info['paymentGroupId']?.toString() ?? '';
                List<String> keys = [chosenKey];
                if (groupId.isNotEmpty) {
                  keys = paidEntries
                      .where((e) =>
                          e.value['paymentGroupId']?.toString() == groupId)
                      .map((e) => e.key)
                      .toList()
                    ..sort();
                }
                await _showReceiptDialog(
                  c: c,
                  paidKeys: keys,
                  method: info['method']?.toString() ?? 'Tunai',
                  paidAtIso: info['paidAt']?.toString() ?? '',
                  receiptNo: groupId.isNotEmpty
                      ? groupId
                      : 'KWT-${c['id']}-${chosenKey.replaceAll('-', '')}',
                );
              },
              icon: const Icon(Icons.receipt_long),
              label: const Text('Buka Kwitansi'),
            ),
          ],
        ),
      ),
    );
  }

  /// Tampilan Kwitansi Resmi BUMDes + Salin Teks WA + Bagikan PDF Kwitansi
  Future<void> _showReceiptDialog({
    required Map<String, dynamic> c,
    required List<String> paidKeys,
    required String method,
    required String paidAtIso,
    required String receiptNo,
  }) async {
    final sortedKeys = paidKeys.toList()..sort();
    final total = sortedKeys.length * tarif;
    final formattedDate = formatDateTimeId(paidAtIso);
    final periodeText = sortedKeys.map(periodLabel).join(', ');
    final phone = c['telp']?.toString().trim() ?? '';

    final waText = '''*KWITANSI PEMBAYARAN IURAN SAMPAH*
*BUMDes Pundung Wangi - Unit Layanan Sampah*
Desa Kepundungan, Kec. Srono, Banyuwangi
----------------------------------------
No. Kwitansi : $receiptNo
Tanggal Bayar: $formattedDate
ID Pelanggan : ${c['id']}
Nama         : ${c['name']}
Alamat       : ${dusunNames[dusun]} (${c['rw']} / ${c['rt']})
Bulan Iuran  : $periodeText (${sortedKeys.length} bln)
Metode Bayar : $method
*Total Bayar : ${rupiah(total)}*
Status       : *LUNAS*
----------------------------------------
Petugas Penagih: $officer
Terima kasih atas partisipasi menjaga kebersihan lingkungan.''';

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xff065f46),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Column(
                  children: [
                    Text('BUMDes PUNDUNG WANGI',
                        style: TextStyle(
                            color: Color(0xffffd54f),
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                    Text('KWITANSI IURAN SAMPAH',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15)),
                    Text('Unit Layanan Sampah Desa Kepundungan',
                        style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xfff8fafc),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _receiptLine('No. Kwitansi', receiptNo),
                    _receiptLine('Waktu Bayar', formattedDate),
                    const Divider(height: 14),
                    _receiptLine('ID Pelanggan', c['id'].toString()),
                    _receiptLine('Nama', c['name'].toString()),
                    _receiptLine(
                        'Wilayah', '${dusunNames[dusun]} (${c['rw']} / ${c['rt']})'),
                    if (phone.isNotEmpty) _receiptLine('No. Telp/WA', phone),
                    const Divider(height: 14),
                    _receiptLine(
                        'Bulan (${sortedKeys.length} bln)', periodeText),
                    _receiptLine('Metode', method),
                    _receiptLine('Petugas', officer),
                    const Divider(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('TOTAL LUNAS',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        Text(rupiah(total),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                                color: Color(0xff047857))),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: waText));
                  toast('Teks kwitansi disalin, siap tempel ke WhatsApp.');
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('SALIN TEKS KWITANSI (WA)'),
              ),
              const SizedBox(height: 6),
              FilledButton.icon(
                onPressed: () => _shareReceiptPdf(
                  c: c,
                  paidKeys: sortedKeys,
                  method: method,
                  formattedDate: formattedDate,
                  receiptNo: receiptNo,
                  total: total,
                ),
                icon: const Icon(Icons.picture_as_pdf, size: 18),
                label: const Text('CETAK / BAGIKAN PDF KWITANSI'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup')),
        ],
      ),
    );
  }

  Widget _receiptLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 96,
              child: Text(label,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ),
            const Text(': ',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            Expanded(
              child: Text(value,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  /// Cetak / Bagikan PDF Kwitansi Resmi
  Future<void> _shareReceiptPdf({
    required Map<String, dynamic> c,
    required List<String> paidKeys,
    required String method,
    required String formattedDate,
    required String receiptNo,
    required int total,
  }) async {
    final doc = pw.Document();
    final periodeText = paidKeys.map(periodLabel).join(', ');
    final qrData =
        'KWITANSI|$receiptNo|BUMDes Pundung Wangi|${c['id']}|${c['name']}|$periodeText|$total|$method|$officer';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(20),
        build: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColor.fromHex('#065f46'), width: 1.5),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                color: PdfColor.fromHex('#065f46'),
                child: pw.Column(
                  children: [
                    pw.Text('BUMDes PUNDUNG WANGI - DESA KEPUNDUNGAN',
                        style: pw.TextStyle(
                            color: PdfColors.amber,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10)),
                    pw.SizedBox(height: 2),
                    pw.Text('KWITANSI PEMBAYARAN IURAN SAMPAH',
                        style: pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 12)),
                    pw.Text('Unit Layanan Sampah - Kec. Srono, Banyuwangi',
                        style: const pw.TextStyle(
                            color: PdfColors.white, fontSize: 8.5)),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Text('No. Kwitansi : $receiptNo',
                  style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold, fontSize: 9.5)),
              pw.Text('Tanggal Bayar : $formattedDate',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.Divider(height: 14, color: PdfColors.grey400),
              pw.Text('Sudah Terima Dari : ${c['name']} (${c['id']})',
                  style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold, fontSize: 10)),
              pw.SizedBox(height: 3),
              pw.Text(
                  'Alamat Wilayah    : ${dusunNames[dusun]} - ${c['rw']} / ${c['rt']}',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 3),
              pw.Text(
                  'Untuk Pembayaran  : Iuran Sampah (${paidKeys.length} bulan)',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 2),
              pw.Text('Rincian Bulan     : $periodeText',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 3),
              pw.Text('Metode Pembayaran : $method',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 12),
              pw.Container(
                width: double.infinity,
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#ecfdf5'),
                  border: pw.Border.all(color: PdfColor.fromHex('#047857')),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('NOMINAL DIBAYAR (LUNAS)',
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10,
                            color: PdfColor.fromHex('#065f46'))),
                    pw.Text(rupiah(total),
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 13,
                            color: PdfColor.fromHex('#065f46'))),
                  ],
                ),
              ),
              pw.Spacer(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: qrData,
                        width: 65,
                        height: 65,
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text('Bukti Sah Digital BUMDes',
                          style: const pw.TextStyle(
                              fontSize: 7.5, color: PdfColors.grey700)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Text('Petugas Penagih,',
                          style: const pw.TextStyle(fontSize: 9)),
                      pw.SizedBox(height: 28),
                      pw.Text(officer,
                          style: pw.TextStyle(
                              fontWeight: pw.FontWeight.bold, fontSize: 10)),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'Kwitansi_${c['id']}_${c['name'].toString().replaceAll(' ', '_')}.pdf',
    );
  }

  Future<void> _cancelPayment(Map<String, dynamic> c) async {
    final paidRecords = records(c['id'].toString())
        .entries
        .where((e) => e.value['paid'] == true)
        .toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    if (paidRecords.isEmpty) {
      toast('Tidak ada pembayaran untuk dibatalkan.');
      return;
    }

    final currentSelectedKey = periodKey(year, month);
    String selected = paidRecords.any((e) => e.key == currentSelectedKey)
        ? currentSelectedKey
        : paidRecords.first.key;

    await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, setD) => AlertDialog(
                title: const Text('Batalkan Pembayaran'),
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pelanggan: ${c['name']}'),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selected,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Pilih bulan yang dibatalkan'),
                        items: paidRecords
                            .map((e) => DropdownMenuItem(
                                  value: e.key,
                                  child: Text(periodLabel(e.key),
                                      overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) => setD(() => selected = v ?? selected),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Pembayaran akan langsung dibatalkan dan status bulan kembali menjadi BELUM BAYAR.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Kembali')),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(foregroundColor: Colors.red),
                    onPressed: () async {
                      final map = records(c['id'].toString());
                      if (!map.containsKey(selected) ||
                          map[selected]?['paid'] != true) {
                        toast(
                            'Pembayaran tidak ditemukan atau sudah dibatalkan.');
                        Navigator.pop(ctx);
                        return;
                      }
                      map.remove(selected);
                      if (map.isEmpty) {
                        ledger.remove(c['id'].toString());
                      } else {
                        ledger[c['id'].toString()] = map;
                      }
                      await _save();
                      if (ctx.mounted) Navigator.pop(ctx);
                      setState(() {});
                      toast(
                          'Pembayaran ${periodLabel(selected)} berhasil dibatalkan.');
                    },
                    child: const Text('Ya, Batalkan'),
                  ),
                ],
              ),
            ));
  }

  Future<void> _editCustomer(Map<String, dynamic> customer) async {
    final id = customer['id'].toString();
    final name = TextEditingController(text: customer['name']?.toString() ?? '');
    final phone = TextEditingController(text: customer['telp']?.toString() ?? '');
    final rt = TextEditingController(text: customer['rt']?.toString() ?? '');
    final address = TextEditingController(text: customer['alamat']?.toString() ?? customer['address']?.toString() ?? '');
    String rw = rwList.contains(customer['rw']) ? customer['rw'].toString() : rwList.first;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
        title: const Text('Edit Data Pelanggan'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('ID: $id', style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 8),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama pelanggan')),
          const SizedBox(height: 8),
          TextField(controller: address, decoration: const InputDecoration(labelText: 'Alamat')),
          const SizedBox(height: 8),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor telepon')),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(initialValue: rw, decoration: const InputDecoration(labelText: 'RW'), items: rwList.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) => setD(() => rw = v ?? rw)),
          const SizedBox(height: 8),
          TextField(controller: rt, decoration: const InputDecoration(labelText: 'RT')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: () async {
            if (name.text.trim().isEmpty || rt.text.trim().isEmpty || !rwList.contains(rw)) {
              toast('Nama, RT, dan RW harus diisi dengan benar.'); return;
            }
            customerEdits[id] = {
              'name': name.text.trim(), 'alamat': address.text.trim(),
              'telp': phone.text.trim(), 'rw': rw, 'rt': rt.text.trim().toUpperCase(),
              'storageKey': '${customer['dusun']}_$rw'
            };
            await _save();
            if (ctx.mounted) Navigator.pop(ctx);
            setState(() {});
            toast('Data pelanggan berhasil diperbarui.');
          }, child: const Text('Simpan Perubahan')),
        ],
      )),
    );
    name.dispose(); phone.dispose(); rt.dispose(); address.dispose();
  }

  Future<void> _setCustomerStatus(Map<String, dynamic> customer, bool makeInactive) async {
    final id = customer['id'].toString();
    if (makeInactive) {
      final reason = TextEditingController();
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Nonaktifkan Pelanggan'),
        content: TextField(controller: reason, decoration: const InputDecoration(labelText: 'Alasan berhenti (opsional)')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Nonaktifkan'))],
      ));
      if (confirmed == true) {
        stopped[id] = {'stoppedFrom': periodKey(year, month), 'reason': reason.text.trim(), 'date': DateTime.now().toIso8601String()};
        await _save(); setState(() {}); toast('Pelanggan dinonaktifkan. Riwayat tetap disimpan.');
      }
      reason.dispose();
    } else {
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Aktifkan Kembali'), content: Text('Aktifkan kembali layanan ${customer['name']}?'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aktifkan'))],
      ));
      if (confirmed == true) { stopped.remove(id); await _save(); setState(() {}); toast('Layanan pelanggan diaktifkan kembali.'); }
    }
  }

  Future<void> _deleteCustomer(Map<String, dynamic> customer) async {
    final id = customer['id'].toString();
    final pin = TextEditingController();
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Hapus Data Pelanggan'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Hapus ${customer['name']} dari daftar pelanggan? Data pembayaran lama tetap disimpan dalam catatan perangkat.'),
        const SizedBox(height: 10),
        TextField(controller: pin, obscureText: true, decoration: const InputDecoration(labelText: 'PIN Admin')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')), FilledButton(onPressed: () {
        if (pin.text != securityPin) { toast('PIN admin salah.'); return; }
        Navigator.pop(ctx, true);
      }, child: const Text('Hapus'))],
    ));
    pin.dispose();
    if (confirmed == true) {
      deletedCustomers[id] = true;
      await _save();
      setState(() {});
      toast('Pelanggan dihapus dari daftar. Riwayat transaksi tidak dihapus.');
    }
  }

  String _csvHeaderKey(String value) => value
      .replaceAll('\uFEFF', '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  Future<void> _importCustomersCsv() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        toast('File CSV tidak dapat dibaca. Coba pilih file lagi.');
        return;
      }
      final content = utf8.decode(bytes, allowMalformed: true);
      final firstLine = content.split(RegExp(r'\r?\n')).first;
      final delimiter = firstLine.contains(';') && firstLine.split(';').length > firstLine.split(',').length
          ? ';'
          : ',';
      final rows = CsvToListConverter(
        fieldDelimiter: delimiter,
        shouldParseNumbers: false,
        eol: '\n',
      ).convert(content);
      if (rows.length < 2) {
        toast('CSV kosong atau hanya berisi judul kolom.');
        return;
      }

      final headers = rows.first.map((e) => _csvHeaderKey(e.toString())).toList();
      int col(List<String> aliases) => headers.indexWhere(aliases.contains);
      final idCol = col(['id', 'idpelanggan', 'nomorid', 'kodepelanggan']);
      final nameCol = col(['nama', 'namapelanggan', 'namalengkap', 'name']);
      final addressCol = col(['alamat', 'address']);
      final rtCol = col(['rt', 'rukuntetangga']);
      final rwCol = col(['rw', 'rukunwarga']);
      final phoneCol = col(['telp', 'telepon', 'nohp', 'nomortelepon', 'hp', 'phone']);
      if (idCol < 0 || nameCol < 0 || rtCol < 0 || rwCol < 0) {
        toast('Kolom wajib CSV: ID, Nama, RT, dan RW.');
        return;
      }
      String cell(List row, int index) =>
          index >= 0 && index < row.length ? row[index].toString().trim() : '';

      final knownIds = <String>{
        ...customers.map((c) => c['id'].toString().toLowerCase()),
        ...customMembers.values.expand((e) => (e as List).map((c) =>
            (c as Map)['id'].toString().toLowerCase())),
      };
      final targetKey = '${dusun}_';
      final additions = <Map<String, dynamic>>[];
      int duplicate = 0, invalid = 0, wrongArea = 0;
      for (final row in rows.skip(1)) {
        if (row.every((v) => v.toString().trim().isEmpty)) continue;
        final idValue = cell(row, idCol).toUpperCase();
        final nameValue = cell(row, nameCol);
        final rtValue = cell(row, rtCol).toUpperCase();
        final rwValue = cell(row, rwCol).toUpperCase();
        if (idValue.isEmpty || nameValue.isEmpty || rtValue.isEmpty || rwValue.isEmpty) {
          invalid++;
          continue;
        }
        if (!rwList.contains(rwValue)) {
          wrongArea++;
          continue;
        }
        if (!knownIds.add(idValue.toLowerCase())) {
          duplicate++;
          continue;
        }
        additions.add({
          'id': idValue,
          'name': nameValue,
          'dusun': dusun,
          'rw': rwValue,
          'rt': rtValue,
          'telp': cell(row, phoneCol),
          'alamat': cell(row, addressCol),
          'storageKey': '$targetKey$rwValue',
        });
      }
      if (additions.isEmpty) {
        toast('Tidak ada pelanggan baru. Duplikat: $duplicate, data tidak lengkap: $invalid, di luar wilayah: $wrongArea.');
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Konfirmasi Impor CSV'),
          content: Text('Akan ditambahkan ${additions.length} pelanggan ke wilayah tugas Anda.\n\nDuplikat: $duplicate\nData tidak lengkap: $invalid\nRW di luar wilayah tugas: $wrongArea\n\nData pelanggan lama tidak akan ditimpa.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Impor')),
          ],
        ),
      );
      if (confirmed != true) return;
      for (final customer in additions) {
        final key = customer['storageKey'].toString();
        final list = List<Map<String, dynamic>>.from(customMembers[key] ?? []);
        list.add(customer);
        customMembers[key] = list;
      }
      await _save();
      if (!mounted) return;
      setState(() {});
      toast('${additions.length} pelanggan berhasil diimpor.');
    } catch (e) {
      toast('Impor CSV gagal: ${e.toString()}');
    }
  }

  Future<void> _addCustomer() async {
    final name = TextEditingController(),
        id = TextEditingController(),
        phone = TextEditingController(),
        address = TextEditingController(),
        rt = TextEditingController(text: 'RT 01');
    String rw = rwList.first;
    await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setD) => AlertDialog(
                    title: const Text('Tambah Pelanggan'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: id,
                          decoration:
                              const InputDecoration(labelText: 'ID pelanggan')),
                      const SizedBox(height: 8),
                      TextField(
                          controller: name,
                          decoration:
                              const InputDecoration(labelText: 'Nama lengkap')),
                      const SizedBox(height: 8),
                      TextField(
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                              labelText: 'Nomor telepon')),
                      const SizedBox(height: 8),
                      TextField(controller: address, decoration: const InputDecoration(labelText: 'Alamat')),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                          initialValue: rw,
                          decoration: const InputDecoration(labelText: 'RW'),
                          items: rwList
                              .map((v) =>
                                  DropdownMenuItem(value: v, child: Text(v)))
                              .toList(),
                          onChanged: (v) => setD(() => rw = v ?? rw)),
                      const SizedBox(height: 8),
                      TextField(
                          controller: rt,
                          decoration: const InputDecoration(
                              labelText: 'RT (contoh RT 01)')),
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal')),
                      FilledButton(
                          onPressed: () {
                            if (name.text.trim().isEmpty ||
                                id.text.trim().isEmpty ||
                                !rwList.contains(rw)) {
                              toast('Lengkapi ID, nama, dan RW.');
                              return;
                            }
                            if ([
                              ...customers,
                              ...customMembers.values.expand((e) =>
                                  (e as List).cast<Map<String, dynamic>>())
                            ].any((c) =>
                                c['id'].toString().toLowerCase() ==
                                id.text.trim().toLowerCase())) {
                              toast('ID pelanggan sudah digunakan.');
                              return;
                            }
                            final key = '${dusun}_$rw';
                            final arr = List<Map<String, dynamic>>.from(
                                customMembers[key] ?? []);
                            arr.add({
                              'id': id.text.trim().toUpperCase(),
                              'name': name.text.trim(),
                              'dusun': dusun,
                              'rw': rw,
                              'rt': rt.text.trim().toUpperCase(),
                              'telp': phone.text.trim(),
                              'alamat': address.text.trim(),
                              'storageKey': key
                            });
                            customMembers[key] = arr;
                            _save();
                            Navigator.pop(ctx);
                            setState(() {});
                            toast('Pelanggan berhasil ditambahkan.');
                          },
                          child: const Text('Simpan'))
                    ])));
    name.dispose();
    id.dispose();
    phone.dispose();
    address.dispose();
    rt.dispose();
  }

  Widget _recapTab() {
    final currentFilterKey = periodKey(year, month);
    final active = areaCustomers.where((c) => !isStoppedFor(c)).toList();
    final paid = active.where((c) => isPaid(c)).toList();
    final unpaid = active
        .where((c) => !isBeforeStart(currentFilterKey) && !isPaid(c))
        .toList();
    final transactions = <Map<String, dynamic>>[];
    int paidMonths = 0;
    int currentPeriodMonths = 0;
    int arrearsPaidMonths = 0;

    for (final c in areaCustomers) {
      final rec = records(c['id'].toString());
      rec.forEach((key, value) {
        if (value['paid'] == true &&
            value['paidInPeriod'] == currentFilterKey) {
          paidMonths++;
          if (value['paymentType'] == 'arrears') {
            arrearsPaidMonths++;
          } else {
            currentPeriodMonths++;
          }
          transactions.add({
            ...c,
            'period': key,
            'method': value['method'] ?? 'Tunai',
            'paidAt': value['paidAt'] ?? '',
            'paymentType': value['paymentType'] ?? 'current'
          });
        }
      });
    }

    final gross = paidMonths * tarif, fees = paidMonths * fee, net = gross - fees;
    final unpaidNominal = unpaid.length * tarif;
    return ListView(padding: const EdgeInsets.all(14), children: [
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Rekapitulasi & Jurnal Iuran',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    _periodDropdown(),
                    const SizedBox(height: 10),
                    Text('${dusunNames[dusun]} - ${rwList.join(', ')}',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54)),
                    const Divider(height: 22),
                    _recapRow('Pelanggan aktif', active.length.toString()),
                    _recapRow('Sudah membayar bulan ini', paid.length.toString()),
                    _recapRow(
                        'Belum membayar bulan ini', unpaid.length.toString()),
                    _recapRow('Total bulan iuran diterima',
                        '$paidMonths bln ($currentPeriodMonths berjalan, $arrearsPaidMonths piutang)'),
                    _recapRow('Penerimaan bruto', rupiah(gross)),
                    _recapRow('Fee penagih (${rupiah(fee)} / iuran)',
                        rupiah(fees)),
                    _recapRow('Setoran bersih ke bendahara', rupiah(net),
                        bold: true),
                    _recapRow(
                        'Piutang bulan berjalan', rupiah(unpaidNominal)),
                    _recapRow('Estimasi tunggakan sebelum bulan ini',
                        rupiah(totalArrears)),
                  ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DAFTAR SUDAH MEMBAYAR (${paid.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.green)),
                    if (paid.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Belum ada pelanggan yang lunas.')),
                    ...paid.map((c) {
                      final r =
                          record(c['id'].toString(), currentFilterKey)!;
                      return ListTile(
                          dense: false,
                          isThreeLine: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.check_circle,
                              color: Colors.green),
                          title: Text(c['name'].toString()),
                          subtitle: Text(
                              '${c['id']} - ${c['rw']} / ${c['rt']} - ${r['method'] ?? 'Tunai'}'),
                          trailing: IconButton(
                            tooltip: 'Kwitansi',
                            icon: const Icon(Icons.receipt,
                                color: Color(0xff0369a1)),
                            onPressed: () => _openReceiptPicker(c,
                                preferredKey: currentFilterKey),
                          ));
                    }),
                  ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DAFTAR BELUM MEMBAYAR (${unpaid.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.red)),
                    if (unpaid.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Semua pelanggan aktif sudah lunas.')),
                    ...unpaid.map((c) => ListTile(
                        dense: false,
                        isThreeLine: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.pending_actions,
                            color: Colors.red),
                        title: Text(c['name'].toString()),
                        subtitle:
                            Text('${c['id']} - ${c['rw']} / ${c['rt']}'),
                        trailing: Text(rupiah(tarif)))),
                  ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Penerimaan pada periode ini (${transactions.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    if (transactions.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Belum ada pembayaran tercatat.')),
                    ...transactions.map((c) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: false,
                        isThreeLine: true,
                        title: Text(c['name'].toString()),
                        subtitle: Text(
                            '${periodLabel(c['period'])} - ${c['method']} (${c['paymentType'] == 'arrears' ? 'Piutang' : 'Berjalan'})'),
                        trailing: Text(rupiah(tarif)))),
                  ]))),
      const SizedBox(height: 6),
      FilledButton.icon(
          onPressed: () => _createPdf(transactions, paid, unpaid, paidMonths,
              gross, fees, net, unpaidNominal),
          icon: const Icon(Icons.picture_as_pdf),
          label: const Text('BUAT & BAGIKAN LAPORAN PDF',
              textAlign: TextAlign.center, softWrap: true)),
    ]);
  }

  Widget _recapRow(String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            softWrap: true,
            style: TextStyle(
                fontSize: 12,
                height: 1.3,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                color: Colors.black87)),
        const SizedBox(height: 2),
        Text(value,
            softWrap: true,
            style: TextStyle(
                fontSize: 13,
                height: 1.3,
                fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                color: bold ? const Color(0xff047857) : Colors.black87))
      ]));

  Future<void> _createPdf(
      List<Map<String, dynamic>> tx,
      List<Map<String, dynamic>> paid,
      List<Map<String, dynamic>> unpaid,
      int paidMonths,
      int gross,
      int fees,
      int net,
      int unpaidNominal) async {
    final doc = pw.Document();
    final reportId =
        'BUMDES-${dusun.toUpperCase()}-${periodKey(year, month)}-${DateTime.now().millisecondsSinceEpoch}';
    final qrPayload =
        'LAPORAN IURAN SAMPAH|$reportId|BUMDes Pundung Wangi|${dusunNames[dusun]}|RW ${rwList.join(', ')}|Periode ${months[month - 1]} $year|Petugas $officer|Lunas ${paid.length}|Belum ${unpaid.length}|Bruto $gross|Fee $fees|Bersih $net|Piutang $unpaidNominal';

    pw.Widget sectionTitle(String title, PdfColor accent) => pw.Container(
          width: double.infinity,
          margin: const pw.EdgeInsets.only(top: 12, bottom: 6),
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#f1f5f9'),
            border: pw.Border(left: pw.BorderSide(color: accent, width: 3)),
          ),
          child: pw.Text(title,
              style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold, fontSize: 10, color: accent)),
        );

    doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(26),
        footer: (ctx) => pw.Container(
              alignment: pw.Alignment.centerRight,
              margin: const pw.EdgeInsets.only(top: 8),
              child: pw.Text(
                  'BUMDes Pundung Wangi - Halaman ${ctx.pageNumber} dari ${ctx.pagesCount}',
                  style: const pw.TextStyle(
                      fontSize: 8, color: PdfColors.grey600)),
            ),
        build: (ctx) => [
              pw.Container(
                  width: double.infinity,
                  color: PdfColor.fromHex('#065f46'),
                  padding: const pw.EdgeInsets.all(12),
                  child: pw.Column(children: [
                    pw.Text('BADAN USAHA MILIK DESA (BUMDes) PUNDUNG WANGI',
                        style: pw.TextStyle(
                            color: PdfColors.amber,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 11)),
                    pw.SizedBox(height: 3),
                    pw.Text('UNIT LAYANAN SAMPAH DESA KEPUNDUNGAN',
                        style: pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 13)),
                    pw.Text(
                        'Kecamatan Srono, Kabupaten Banyuwangi - Jawa Timur',
                        style: const pw.TextStyle(
                            color: PdfColors.white, fontSize: 9)),
                  ])),
              pw.SizedBox(height: 12),
              pw.Center(
                  child: pw.Text(
                      'LAPORAN REKAPITULASI & JURNAL IURAN SAMPAH',
                      style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold, fontSize: 12))),
              pw.SizedBox(height: 8),
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                          'Periode Laporan : ${months[month - 1]} $year   |   Wilayah : ${dusunNames[dusun]} (${rwList.join(', ')})',
                          style: const pw.TextStyle(fontSize: 9)),
                      pw.SizedBox(height: 2),
                      pw.Text(
                          'Petugas Penagih : $officer   |   Tanggal Cetak : ${DateTime.now().day}-${DateTime.now().month}-${DateTime.now().year}',
                          style: const pw.TextStyle(fontSize: 9)),
                      pw.SizedBox(height: 2),
                      pw.Text('ID Laporan : $reportId',
                          style: const pw.TextStyle(
                              fontSize: 8, color: PdfColors.grey700)),
                    ]),
              ),
              sectionTitle('I. DAFTAR PENERIMAAN PEMBAYARAN (${tx.length})',
                  PdfColor.fromHex('#065f46')),
              if (tx.isEmpty)
                pw.Text('Tidak ada penerimaan pembayaran pada periode ini.',
                    style: const pw.TextStyle(fontSize: 9))
              else
                pw.TableHelper.fromTextArray(
                    headerStyle: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 8.5,
                        color: PdfColors.white),
                    headerDecoration:
                        pw.BoxDecoration(color: PdfColor.fromHex('#065f46')),
                    cellStyle: const pw.TextStyle(fontSize: 8.5),
                    cellPadding: const pw.EdgeInsets.symmetric(
                        horizontal: 5, vertical: 4),
                    headers: [
                      'No',
                      'Nama Pelanggan',
                      'RW / RT',
                      'Bulan Iuran',
                      'Metode',
                      'Nominal'
                    ],
                    data: tx
                        .asMap()
                        .entries
                        .map((e) => [
                              '${e.key + 1}',
                              e.value['name'],
                              '${e.value['rw']} / ${e.value['rt']}',
                              periodLabel(e.value['period']),
                              e.value['method'],
                              rupiah(tarif)
                            ])
                        .toList()),
              sectionTitle(
                  'II. DAFTAR PELANGGAN SUDAH MEMBAYAR (${paid.length})',
                  PdfColors.green800),
              if (paid.isEmpty)
                pw.Text('Belum ada pelanggan yang lunas pada periode ini.',
                    style: const pw.TextStyle(fontSize: 9))
              else
                pw.TableHelper.fromTextArray(
                    headerStyle: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 8.5,
                        color: PdfColors.white),
                    headerDecoration:
                        const pw.BoxDecoration(color: PdfColors.green800),
                    cellStyle: const pw.TextStyle(fontSize: 8.5),
                    cellPadding: const pw.EdgeInsets.symmetric(
                        horizontal: 5, vertical: 4),
                    headers: ['No', 'Nama Pelanggan', 'ID', 'RW / RT', 'Status'],
                    data: paid
                        .asMap()
                        .entries
                        .map((e) => [
                              '${e.key + 1}',
                              e.value['name'],
                              e.value['id'],
                              '${e.value['rw']} / ${e.value['rt']}',
                              'LUNAS'
                            ])
                        .toList()),
              sectionTitle(
                  'III. DAFTAR PELANGGAN BELUM MEMBAYAR (${unpaid.length})',
                  PdfColors.red800),
              if (unpaid.isEmpty)
                pw.Text('Semua pelanggan aktif sudah lunas.',
                    style: const pw.TextStyle(fontSize: 9))
              else
                pw.TableHelper.fromTextArray(
                    headerStyle: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 8.5,
                        color: PdfColors.white),
                    headerDecoration:
                        const pw.BoxDecoration(color: PdfColors.red800),
                    cellStyle: const pw.TextStyle(fontSize: 8.5),
                    cellPadding: const pw.EdgeInsets.symmetric(
                        horizontal: 5, vertical: 4),
                    headers: ['No', 'Nama Pelanggan', 'ID', 'RW / RT', 'Tagihan'],
                    data: unpaid
                        .asMap()
                        .entries
                        .map((e) => [
                              '${e.key + 1}',
                              e.value['name'],
                              e.value['id'],
                              '${e.value['rw']} / ${e.value['rt']}',
                              rupiah(tarif)
                            ])
                        .toList()),
              pw.SizedBox(height: 18),
              pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                        child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                          pw.Text('TANDA TANGAN DIGITAL',
                              style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold, fontSize: 9)),
                          pw.SizedBox(height: 3),
                          pw.Text('Petugas penagih wilayah',
                              style: const pw.TextStyle(fontSize: 9)),
                          pw.SizedBox(height: 34),
                          pw.Text(officer,
                              style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold, fontSize: 10)),
                          pw.Text('ID: $reportId',
                              style: const pw.TextStyle(
                                  fontSize: 7.5, color: PdfColors.grey700)),
                        ])),
                    pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.BarcodeWidget(
                              barcode: pw.Barcode.qrCode(),
                              data: qrPayload,
                              width: 85,
                              height: 85),
                          pw.SizedBox(height: 3),
                          pw.Text('Verifikasi Digital BUMDes',
                              style: const pw.TextStyle(
                                  fontSize: 7, color: PdfColors.grey700)),
                        ]),
                  ]),
              pw.SizedBox(height: 14),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#f8fafc'),
                  border: pw.Border.all(color: PdfColor.fromHex('#065f46')),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('RINGKASAN SETORAN & POTONGAN FEE PENAGIH',
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 9.5,
                            color: PdfColor.fromHex('#065f46'))),
                    pw.Divider(color: PdfColors.grey400, height: 10),
                    pw.Text(
                        'Jumlah Iuran Diterima : $paidMonths bulan x ${rupiah(tarif)}',
                        style: const pw.TextStyle(fontSize: 9)),
                    pw.SizedBox(height: 3),
                    pw.Text('Penerimaan Bruto : ${rupiah(gross)}',
                        style: const pw.TextStyle(fontSize: 9)),
                    pw.SizedBox(height: 3),
                    pw.Text(
                        'Potongan Fee Penagih ($paidMonths x ${rupiah(fee)}) : - ${rupiah(fees)}',
                        style: pw.TextStyle(
                            fontSize: 9, color: PdfColors.red800)),
                    pw.Divider(color: PdfColors.grey400, height: 10),
                    pw.Text(
                        'Setoran Bersih ke Bendahara : ${rupiah(net)}',
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10.5,
                            color: PdfColor.fromHex('#065f46'))),
                    pw.SizedBox(height: 6),
                    pw.Text(
                        'Piutang Bulan Berjalan (${unpaid.length} plg) : ${rupiah(unpaidNominal)}',
                        style: const pw.TextStyle(
                            fontSize: 8.5, color: PdfColors.grey800)),
                    pw.SizedBox(height: 2),
                    pw.Text(
                        'Estimasi Tunggakan Sebelumnya : ${rupiah(totalArrears)}',
                        style: const pw.TextStyle(
                            fontSize: 8.5, color: PdfColors.grey800)),
                  ],
                ),
              ),
            ]));
    await Printing.sharePdf(
        bytes: await doc.save(),
        filename: 'Rekap_Iuran_Sampah_${dusun}_${periodKey(year, month)}.pdf');
  }

  Widget _settingsTab() => ListView(padding: const EdgeInsets.all(14), children: [
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Periode Mulai Penagihan',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      const Text(
                          'Bulan sebelum periode ini tidak dihitung sebagai tagihan/piutang.',
                          style:
                              TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                            child: DropdownButtonFormField<int>(
                                initialValue: billingStart,
                                decoration: const InputDecoration(
                                    labelText: 'Mulai bulan'),
                                items: List.generate(
                                    12,
                                    (i) => DropdownMenuItem(
                                        value: i, child: Text(months[i]))),
                                onChanged: (v) async {
                                  if (v != null) {
                                    setState(() => billingStart = v);
                                    await prefs!.setInt('billingStart', v);
                                  }
                                })),
                        const SizedBox(width: 8),
                        SizedBox(
                            width: 110,
                            child: DropdownButtonFormField<int>(
                                initialValue: billingStartYear,
                                decoration: const InputDecoration(
                                    labelText: 'Tahun'),
                                items: List.generate(
                                        7, (i) => DateTime.now().year - 3 + i)
                                    .map((y) => DropdownMenuItem(
                                        value: y, child: Text('$y')))
                                    .toList(),
                                onChanged: (v) async {
                                  if (v != null) {
                                    setState(() => billingStartYear = v);
                                    await prefs!
                                        .setInt('billingStartYear', v);
                                  }
                                })),
                      ]),
                    ]))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Berhenti Layanan Pelanggan',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      Text(
                          '${stopped.length} pelanggan memiliki catatan berhenti layanan.'),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                          onPressed: _stopService,
                          icon: const Icon(Icons.pause_circle),
                          label: const Text('Kelola pelanggan berhenti')),
                    ]))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cadangan & Pemulihan Data',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      const Text(
                          'Simpan cadangan JSON secara berkala atau pulihkan dari cadangan sebelumnya.',
                          style: TextStyle(fontSize: 12)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        OutlinedButton.icon(
                            onPressed: _backup,
                            icon: const Icon(Icons.backup),
                            label: const Text('Cadangan JSON')),
                        OutlinedButton.icon(
                            onPressed: _restoreBackup,
                            icon: const Icon(Icons.restore),
                            label: const Text('Pulihkan JSON')),
                      ]),
                    ]))),
        const SizedBox(height: 8),
        const Center(
            child: Text('Penagihan Iuran Sampah - BUMDes Pundung Wangi',
                style: TextStyle(fontSize: 11, color: Colors.black45))),
      ]);

  Future<void> _stopService() async {
    String selectedId = '';
    final pin = TextEditingController(), reason = TextEditingController();
    await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setD) => AlertDialog(
                    title: const Text('Berhenti Layanan'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<String>(
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Pelanggan'),
                          items: areaCustomers.map((c) {
                            final isOff = stopped.containsKey(c['id']);
                            return DropdownMenuItem(
                                value: c['id'].toString(),
                                child: Text(
                                    '${c['name']} (${c['id']})${isOff ? ' [NONAKTIF]' : ''}',
                                    overflow: TextOverflow.ellipsis));
                          }).toList(),
                          onChanged: (v) => setD(() => selectedId = v ?? '')),
                      const SizedBox(height: 8),
                      TextField(
                          controller: reason,
                          decoration: const InputDecoration(
                              labelText: 'Alasan berhenti')),
                      const SizedBox(height: 8),
                      TextField(
                          controller: pin,
                          obscureText: true,
                          decoration:
                              const InputDecoration(labelText: 'PIN Admin')),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () async {
                            if (pin.text != securityPin) {
                              toast('PIN admin salah.');
                              return;
                            }
                            if (selectedId.isEmpty ||
                                !stopped.containsKey(selectedId)) {
                              toast('Pilih pelanggan yang sedang nonaktif.');
                              return;
                            }
                            stopped.remove(selectedId);
                            await _save();
                            if (ctx.mounted) Navigator.pop(ctx);
                            setState(() {});
                            toast('Layanan pelanggan diaktifkan kembali.');
                          },
                          child: const Text('Aktifkan kembali')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal')),
                      FilledButton(
                          onPressed: () async {
                            if (pin.text != securityPin) {
                              toast('PIN admin salah.');
                              return;
                            }
                            if (selectedId.isEmpty) {
                              toast('Pilih pelanggan.');
                              return;
                            }
                            stopped[selectedId] = {
                              'stoppedFrom': periodKey(year, month),
                              'reason': reason.text,
                              'date': DateTime.now().toIso8601String()
                            };
                            await _save();
                            if (ctx.mounted) Navigator.pop(ctx);
                            setState(() {});
                            toast('Layanan pelanggan dinonaktifkan.');
                          },
                          child: const Text('Nonaktifkan'))
                    ])));
    pin.dispose();
    reason.dispose();
  }

  Future<void> _backup() async {
    final data = jsonEncode({
      'ledger': ledger,
      'stopped': stopped,
      'customMembers': customMembers,
      'customerEdits': customerEdits,
      'deletedCustomers': deletedCustomers,
      'createdAt': DateTime.now().toIso8601String()
    });
    await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Cadangan Data JSON'),
                content: SizedBox(
                    width: 400,
                    child: SingleChildScrollView(
                        child: SelectableText(data,
                            style: const TextStyle(fontSize: 10)))),
                actions: [
                  TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: data));
                        toast('Data cadangan disalin ke clipboard.');
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Salin')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Tutup'))
                ]));
  }

  Future<void> _restoreBackup() async {
    final input = TextEditingController();
    await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Pulihkan Data JSON'),
                content: TextField(
                    controller: input,
                    maxLines: 6,
                    decoration: const InputDecoration(
                        hintText: 'Tempel (paste) teks JSON cadangan di sini')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () async {
                        try {
                          final decoded = jsonDecode(input.text.trim())
                              as Map<String, dynamic>;
                          if (decoded.containsKey('ledger')) {
                            ledger =
                                Map<String, dynamic>.from(decoded['ledger']);
                          }
                          if (decoded.containsKey('stopped')) {
                            stopped =
                                Map<String, dynamic>.from(decoded['stopped']);
                          }
                          if (decoded.containsKey('customMembers')) {
                            customMembers = Map<String, dynamic>.from(decoded['customMembers']);
                          }
                          if (decoded.containsKey('customerEdits')) {
                            customerEdits = Map<String, dynamic>.from(decoded['customerEdits']);
                          }
                          if (decoded.containsKey('deletedCustomers')) {
                            deletedCustomers = Map<String, dynamic>.from(decoded['deletedCustomers']);
                          }
                          await _save();
                          if (ctx.mounted) Navigator.pop(ctx);
                          setState(() {});
                          toast('Data cadangan berhasil dipulihkan.');
                        } catch (_) {
                          toast('Format JSON tidak valid.');
                        }
                      },
                      child: const Text('Pulihkan'))
                ]));
    input.dispose();
  }

  Future<void> _resetDevice() async {
    final pin = TextEditingController();
    await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Reset Pengaturan Perangkat'),
                content: TextField(
                    controller: pin,
                    obscureText: true,
                    decoration:
                        const InputDecoration(labelText: 'PIN sekuriti')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () async {
                        if (pin.text != securityPin) {
                          toast('PIN sekuriti salah.');
                          return;
                        }
                        await prefs!.setBool('configured', false);
                        await prefs!.setBool('loggedIn', false);
                        setState(() => configured = false);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Reset'))
                ]));
    pin.dispose();
  }
}

class LoginPage extends StatefulWidget {
  final Future<void> Function(String, String) onLogin;
  final Future<void> Function() onReset;
  const LoginPage({super.key, required this.onLogin, required this.onReset});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final u = TextEditingController(), p = TextEditingController();
  bool show = false;

  @override
  void dispose() {
    u.dispose();
    p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: Container(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff065f46), Color(0xff0f766e)])),
          child: SafeArea(
              child: Center(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(22),
                      child: Column(children: [
                        Image.asset('assets/app_logo.png',
                            width: 120, height: 120),
                        const SizedBox(height: 14),
                        const Text('BUMDes PUNDUNG WANGI',
                            style: TextStyle(
                                color: Color(0xffffd54f),
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2)),
                        const Text('UNIT LAYANAN SAMPAH\nDESA KEPUNDUNGAN',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 18)),
                        const SizedBox(height: 28),
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(22),
                                child: Column(children: [
                                  const Text('Login Petugas Penagih',
                                      style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 16),
                                  TextField(
                                      controller: u,
                                      decoration: const InputDecoration(
                                          labelText: 'Username / ID Petugas',
                                          prefixIcon: Icon(Icons.person))),
                                  const SizedBox(height: 12),
                                  TextField(
                                      controller: p,
                                      obscureText: !show,
                                      decoration: InputDecoration(
                                          labelText: 'Kata sandi',
                                          prefixIcon: const Icon(Icons.lock),
                                          suffixIcon: IconButton(
                                              onPressed: () =>
                                                  setState(() => show = !show),
                                              icon: Icon(show
                                                  ? Icons.visibility_off
                                                  : Icons.visibility)))),
                                  const SizedBox(height: 18),
                                  SizedBox(
                                      width: double.infinity,
                                      child: FilledButton(
                                          onPressed: () =>
                                              widget.onLogin(u.text, p.text),
                                          child: const Text('MASUK'))),
                                  const SizedBox(height: 10),
                                  const Text(
                                      'Login awal: petugas - Sandi: 123456',
                                      style: TextStyle(
                                          fontSize: 11, color: Colors.black54)),
                                  TextButton(
                                      onPressed: widget.onReset,
                                      child: const Text(
                                          'Reset Pengaturan Akun & Wilayah',
                                          style: TextStyle(color: Colors.red))),
                                ]))),
                        const SizedBox(height: 12),
                        const Text('Kecamatan Srono, Kabupaten Banyuwangi',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 12)),
                      ]))))));
}

class SetupPage extends StatefulWidget {
  final Future<void> Function(String, String, String, String, List<String>)
      onSave;
  const SetupPage({super.key, required this.onSave});
  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final n = TextEditingController(text: 'Petugas Lapangan'),
      u = TextEditingController(text: 'petugas'),
      p = TextEditingController(text: '123456');
  String area = 'kepundungan';
  final selected = <String>{'RW 01'};

  @override
  void dispose() {
    n.dispose();
    u.dispose();
    p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
        Center(child: Image.asset('assets/app_logo.png', width: 100, height: 100)),
        const Text('Pengaturan Awal Petugas',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
        const Text('Tentukan akun dan wilayah penagihan perangkat ini.',
            textAlign: TextAlign.center),
        const SizedBox(height: 20),
        TextField(
            controller: n,
            decoration: const InputDecoration(labelText: 'Nama petugas')),
        const SizedBox(height: 10),
        TextField(
            controller: u,
            decoration: const InputDecoration(labelText: 'Username')),
        const SizedBox(height: 10),
        TextField(
            controller: p,
            decoration: const InputDecoration(labelText: 'Password')),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
            initialValue: area,
            decoration: const InputDecoration(labelText: 'Dusun'),
            items: dusunNames.entries
                .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (v) => setState(() {
                  area = v ?? area;
                  selected.clear();
                  selected.add(dusunRws[area]!.first);
                })),
        const SizedBox(height: 10),
        const Text('Pilih RW tugas',
            style: TextStyle(fontWeight: FontWeight.bold)),
        ...dusunRws[area]!.map((r) => CheckboxListTile(
            dense: false,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(r, softWrap: true),
            value: selected.contains(r),
            onChanged: (v) => setState(
                () => v == true ? selected.add(r) : selected.remove(r)))),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: () =>
                widget.onSave(n.text, u.text, p.text, area, selected.toList()),
            icon: const Icon(Icons.save),
            label: const Text('SIMPAN PENGATURAN & MASUK')),
      ])));
}
