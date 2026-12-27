import 'dart:convert';

import '../context.dart';
import '../db/database.dart';
import '../inventory/stock.dart';
import '../security/auth.dart';
import '../security/permissions.dart';
import '../util/common.dart';

/// Switchable features. A module that is off hides its screens and its
/// service rejects use with `module_off` where it matters.
const allModules = <String>[
  'purchases', 'batches_expiry', 'routes', 'vehicles', 'orders', 'schemes', 'containers', 'deposits',
  'water', 'subscriptions', 'dispensers', 'commissions', 'expenses', 'accounting', 'sync', 'whatsapp',
  'thermal_printing', 'gps', 'barcode', 'tax', 'multi_warehouse', 'credit_limits',
];

const allWorkflows = <String>['pre_sales', 'van_sales', 'counter_sales', 'direct_delivery'];

class BusinessPreset {
  final String key, name, nameUr;
  final List<String> modules, workflows;
  final List<String> units;
  const BusinessPreset(this.key, this.name, this.nameUr, this.modules, this.workflows, this.units);
}

const _core = ['purchases', 'routes', 'vehicles', 'orders', 'expenses', 'accounting', 'sync', 'whatsapp',
  'thermal_printing', 'barcode', 'credit_limits'];

const businessPresets = <BusinessPreset>[
  BusinessPreset('general', 'General Distribution', 'جنرل ڈسٹری بیوشن', [..._core, 'schemes', 'commissions'],
      ['pre_sales', 'van_sales', 'counter_sales'], ['Piece', 'Pack', 'Carton', 'Box']),
  BusinessPreset('fmcg', 'FMCG / Grocery', 'ایف ایم سی جی / کریانہ', [..._core, 'schemes', 'commissions', 'batches_expiry'],
      ['pre_sales', 'van_sales'], ['Piece', 'Pack', 'Dozen', 'Carton']),
  BusinessPreset('beverages', 'Soft Drinks & Beverages', 'مشروبات', [..._core, 'schemes', 'commissions', 'containers', 'deposits', 'batches_expiry'],
      ['van_sales', 'pre_sales'], ['Bottle', 'Can', 'Crate', 'Carton']),
  BusinessPreset('mineral_water', 'Mineral Water Home Delivery', 'منرل واٹر ہوم ڈیلیوری',
      [..._core, 'containers', 'deposits', 'water', 'subscriptions', 'dispensers', 'commissions'],
      ['van_sales', 'direct_delivery', 'pre_sales'], ['Bottle', 'Pack', 'Carton']),
  BusinessPreset('dairy', 'Dairy & Milk', 'دودھ اور ڈیری', [..._core, 'containers', 'subscriptions', 'batches_expiry'],
      ['direct_delivery', 'van_sales'], ['Litre', 'Kg', 'Pack', 'Crate']),
  BusinessPreset('bakery', 'Bakery & Snacks', 'بیکری اور اسنیکس', [..._core, 'batches_expiry', 'schemes'],
      ['van_sales', 'pre_sales'], ['Piece', 'Pack', 'Carton', 'Tray']),
  BusinessPreset('pharma', 'Pharmaceutical Distribution', 'ادویات کی ڈسٹری بیوشن', [..._core, 'batches_expiry', 'schemes', 'tax'],
      ['pre_sales', 'counter_sales'], ['Strip', 'Box', 'Bottle', 'Carton']),
  BusinessPreset('gas', 'LPG Cylinders', 'ایل پی جی سلنڈر', [..._core, 'containers', 'deposits'],
      ['direct_delivery', 'counter_sales', 'van_sales'], ['Cylinder', 'Kg']),
  BusinessPreset('frozen', 'Frozen & Chilled Foods', 'فروزن فوڈز', [..._core, 'batches_expiry', 'schemes'],
      ['pre_sales', 'van_sales'], ['Pack', 'Kg', 'Carton']),
  BusinessPreset('cosmetics', 'Cosmetics & Personal Care', 'کاسمیٹکس', [..._core, 'schemes', 'commissions', 'batches_expiry'],
      ['pre_sales', 'counter_sales'], ['Piece', 'Dozen', 'Box', 'Carton']),
  BusinessPreset('custom', 'Custom / Other', 'دیگر', _core, ['counter_sales'], ['Piece', 'Carton']),
];

BusinessPreset presetFor(String key) =>
    businessPresets.firstWhere((p) => p.key == key, orElse: () => businessPresets.last);

class SetupInput {
  String businessName, ownerName, phone;
  String? address, city, ntn, strn, logoPath, whatsapp, email;
  String businessType, language, numberPrefix;
  String warehouseName;
  String adminUsername, adminPassword;
  String? adminPin;
  List<String>? modules, workflows;
  bool allowNegativeStock;
  int defaultTaxBp;
  SetupInput({
    required this.businessName,
    required this.ownerName,
    required this.phone,
    required this.businessType,
    required this.adminUsername,
    required this.adminPassword,
    this.adminPin,
    this.address,
    this.city,
    this.ntn,
    this.strn,
    this.logoPath,
    this.whatsapp,
    this.email,
    this.language = 'en',
    this.numberPrefix = '',
    this.warehouseName = 'Main Warehouse',
    this.modules,
    this.workflows,
    this.allowNegativeStock = false,
    this.defaultTaxBp = 0,
  });
}

/// First-run wizard and switchable features.
class SetupService {
  /// Fresh start: keeps customers (with route, shop no. and credit limit),
  /// staff, users, routes, vehicles, suppliers and settings; removes products,
  /// stock and every sale, payment, purchase, expense and balance. Make a
  /// backup first.
  static const _freshKeep = {
    'settings', 'sequences', 'roles', 'staff', 'users', 'audit_log', 'cities', 'zones', 'areas', 'accounts', 'locations',
    'vehicles', 'routes', 'container_types', 'suppliers', 'customers', 'expense_categories', 'devices', 'backup_history',
    'cloud_log', 'outbox', 'inbox', 'imported_packages', 'sync_conflicts',
  };

  /// 1.4.11 (his ask): the office's own bills, customers and purchases are
  /// numbered again from 001 in date order (INV-001, CUS-001, P-001), and
  /// new ones carry on from there. Links stay as they are (by id); the
  /// matching ledger lines get the new bill number in their note. Numbers
  /// made on phones (with the phone's own start, e.g. D1-INV-...) stay.
  /// Runs once; returns false when already done. Take a backup first.
  bool renumberDocsOnce() {
    if (db.setting('numbering_1411') != null || (db.setting('number_prefix') ?? '').isNotEmpty) return false;
    db.tx(() {
      void redo(String table, String col, String like, String newPrefix, String seq,
          {String order = 'created_at, id', void Function(String id, String oldNo, String newNo)? also}) {
        final rows = db.query('SELECT id, $col FROM $table WHERE $col LIKE ? ORDER BY $order', [like]);
        for (final r in rows) {
          db.exec('UPDATE $table SET $col = ? WHERE id = ?', ['tmp-${r['id']}', r['id']]);
        }
        var n = 0;
        for (final r in rows) {
          n++;
          final no = '$newPrefix${n.toString().padLeft(3, '0')}';
          db.exec('UPDATE $table SET $col = ? WHERE id = ?', [no, r['id']]);
          also?.call(r['id'] as String, r[col] as String, no);
        }
        final used = db.intOf('SELECT COUNT(*) FROM $table WHERE $col LIKE ?', ['$newPrefix%']);
        db.exec('INSERT INTO sequences(name, next) VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET next = excluded.next', [seq, used + 1]);
      }

      redo('invoices', 'invoice_no', 'INV-%', 'INV-', 'invoice', order: 'date, invoice_no', also: (id, oldNo, no) {
        db.exec('UPDATE journal_entries SET memo = replace(memo, ?, ?) WHERE source_id = ? AND memo LIKE ?', [oldNo, no, id, '%$oldNo%']);
      });
      redo('customers', 'code', 'C-%', 'CUS-', 'customer', order: 'code');
      db.exec('UPDATE customers SET rev = rev + 1');
      redo('purchases', 'purchase_no', 'PUR-%', 'P-', 'purchase', order: 'date, purchase_no');
      db.setSetting('numbering_1411', ctx.now());
    });
    return true;
  }

  Map<String, int> freshStartKeepCustomers(Actor actor) {
    actor.require(Perm.setup);
    ctx.guardWrite();
    final tables = [
      for (final r in db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"))
        r['name'] as String,
    ].where((t) => !_freshKeep.contains(t)).toList();
    final removed = <String, int>{};
    // The guards that keep posted journals unchanged are lifted only for this wipe.
    final guards = [
      for (final r in db.query("SELECT sql FROM sqlite_master WHERE type = 'trigger' AND tbl_name IN ('journal_entries','journal_lines')"))
        r['sql'] as String,
    ];
    final guardNames = [
      for (final r in db.query("SELECT name FROM sqlite_master WHERE type = 'trigger' AND tbl_name IN ('journal_entries','journal_lines')"))
        r['name'] as String,
    ];
    db.raw.execute('PRAGMA foreign_keys = OFF');
    try {
      db.tx(() {
        for (final g in guardNames) {
          db.exec('DROP TRIGGER IF EXISTS "$g"');
        }
        for (final t in tables) {
          removed[t] = db.intOf('SELECT COUNT(*) FROM "$t"');
          db.exec('DELETE FROM "$t"');
        }
        // Bill and voucher numbers start again; customer codes and sync counters stay.
        db.exec("DELETE FROM sequences WHERE name NOT LIKE 'customer%' AND name NOT LIKE 'device_out%' "
            "AND name NOT LIKE 'outbox%' AND name NOT LIKE 'office_out%'");
        db.exec('UPDATE customers SET rev = rev + 1');
        for (final g in guards) {
          db.exec(g);
        }
      });
    } finally {
      db.raw.execute('PRAGMA foreign_keys = ON');
    }
    ctx.audit(actor, 'setup.fresh_start', details: {'customers_kept': db.intOf('SELECT COUNT(*) FROM customers')});
    return removed;
  }

  final Ctx ctx;
  final UserService users;
  final StockService stock;
  SetupService(this.ctx, this.users, this.stock);
  ZdmDatabase get db => ctx.db;

  bool get isSetUp => db.setting('setup_done') == '1';

  /// Runs once. Creates settings, the first warehouse and the owner login.
  ({String ownerUserId, String warehouseId}) run(SetupInput s) {
    require(!isSetUp, 'already_setup', 'Setup already completed');
    require(s.businessName.trim().isNotEmpty, 'name_required', 'Business name required');
    require(s.ownerName.trim().isNotEmpty, 'owner_required', 'Owner name required');
    require(['en', 'ur'].contains(s.language), 'bad_language', 'Language must be English or Urdu');
    require(RegExp(r'^[A-Z0-9]{0,4}$').hasMatch(s.numberPrefix), 'bad_prefix', 'Number prefix: up to 4 capital letters/digits');
    final preset = presetFor(s.businessType);
    final modules = (s.modules ?? preset.modules).where(allModules.contains).toSet().toList()..sort();
    final workflows = (s.workflows ?? preset.workflows).where(allWorkflows.contains).toSet().toList();
    require(workflows.isNotEmpty, 'workflow_required', 'Choose at least one sales workflow');
    final sys = Actor.system();
    return db.tx(() {
      final settings = <String, String?>{
        'business_name': s.businessName.trim(), 'owner_name': s.ownerName.trim(), 'phone': s.phone,
        'whatsapp': s.whatsapp, 'email': s.email, 'address': s.address, 'city': s.city, 'ntn': s.ntn, 'strn': s.strn,
        'logo_path': s.logoPath, 'business_type': preset.key, 'language': s.language, 'currency': 'PKR',
        'timezone': 'Asia/Karachi', 'number_prefix': s.numberPrefix, 'modules': jsonEncode(modules),
        'workflows': jsonEncode(workflows), 'allow_negative_stock': s.allowNegativeStock ? '1' : '0',
        'default_tax_bp': '${s.defaultTaxBp}', 'costing_method': 'weighted_average',
      };
      for (final e in settings.entries) {
        if (e.value != null) db.setSetting(e.key, e.value!);
      }
      users.seedRoles();
      final uid = users.create(sys, username: s.adminUsername, displayName: s.ownerName.trim(), role: DefaultRoles.owner,
          password: s.adminPassword, pin: s.adminPin);
      final wh = stock.warehouses().isEmpty ? stock.createWarehouse(sys, s.warehouseName) : stock.warehouses().first['id'] as String;
      db.setSetting('setup_done', '1');
      db.setSetting('setup_at', ctx.now());
      ctx.audit(sys, 'setup.complete', details: {'type': preset.key, 'modules': modules});
      return (ownerUserId: uid, warehouseId: wh);
    });
  }

  List<String> modules() => (jsonDecode(db.setting('modules') ?? '[]') as List).cast<String>();
  List<String> workflows() => (jsonDecode(db.setting('workflows') ?? '[]') as List).cast<String>();
  /// A module is usable when it is switched on and the license allows it.
  bool moduleOn(String m) => modules().contains(m) && (ctx.licensedModules()?.contains(m) ?? true);
  bool workflowOn(String w) => workflows().contains(w);

  /// Screens and tools the owner can switch off (Settings > Features).
  /// All are on until switched off; an off one is hidden everywhere.
  static const features = <String, String>{
    'carton_piece': 'Carton and piece (buy and sell in both)',
    'recovery_list': 'Recovery list and WhatsApp reminders',
    'route': 'Customer routes',
    'purchases': 'Purchases and suppliers',
    'reorder_low_stock': 'Purchase orders (tab in Purchases)',
    'supplier_dues': 'Supplier payments and reminders',
    'expenses': 'Expenses',
    'staff_pay': 'Staff and salaries',
    'dispatch': 'Dispatch and load sheets',
    'vehicles': 'Vehicles, loading and closing',
    'team_today': 'Team today',
    'reports': 'Reports',
    'insights': 'Insights',
    'activity': 'Activity (old bills, reprint)',
    'zdm_cloud': 'ZDM Cloud (internet sync)',
    'rate_list_whatsapp': 'Rate list on WhatsApp',
    'day_summary_whatsapp': "Today's summary on WhatsApp",
    'khata_pdf': 'Customer khata PDF',
    'bank_card': 'Cash in bank on the home page',
    'real_money': 'Set the real cash and bank amount',
    'supplier_old_balance': 'Supplier old balance',
    'khata_settlement': 'Khata settlement (customers and staff)',
    'cash_count': 'Night cash count',
    'late_payers': 'Shops that have not paid for some days',
  };

  Set<String> featuresOff() => {
        ...((jsonDecode(db.setting('features_off') ?? '[]') as List).cast<String>()),
        ...((jsonDecode(db.setting('office_features_off') ?? '[]') as List).cast<String>()),
        // Hidden until switched on, unless the business already has purchase orders.
        if (db.setting('purchase_orders_on') != '1' && db.one('SELECT 1 FROM purchase_orders LIMIT 1') == null) 'reorder_low_stock',
      };

  /// True unless the owner switched [key] off. Keys that are not
  /// switchable are always on.
  bool featureOn(String key) => !features.containsKey(key) || !featuresOff().contains(key);

  void setFeature(Actor actor, String key, bool on) {
    actor.require(Perm.setup);
    require(features.containsKey(key), 'bad_feature', 'Unknown feature');
    final off = (jsonDecode(db.setting('features_off') ?? '[]') as List).cast<String>().toSet();
    on ? off.remove(key) : off.add(key);
    db.setSetting('features_off', jsonEncode(off.toList()..sort()));
    if (key == 'reorder_low_stock') db.setSetting('purchase_orders_on', on ? '1' : '0');
    ctx.audit(actor, 'settings.feature', details: {'feature': key, 'on': on});
  }

  void setModule(Actor actor, String module, bool on) {
    actor.require(Perm.settingsManage);
    require(allModules.contains(module), 'bad_module', 'Unknown module');
    final lic = ctx.licensedModules();
    if (on && lic != null && !lic.contains(module)) {
      throw ValidationError('module_not_licensed', 'Your license does not include this module');
    }
    final m = modules().toSet();
    on ? m.add(module) : m.remove(module);
    db.setSetting('modules', jsonEncode(m.toList()..sort()));
    ctx.audit(actor, 'settings.module', details: {'module': module, 'on': on});
  }

  void setWorkflow(Actor actor, String workflow, bool on) {
    actor.require(Perm.settingsManage);
    require(allWorkflows.contains(workflow), 'bad_workflow', 'Unknown workflow');
    final w = workflows().toSet();
    on ? w.add(workflow) : w.remove(workflow);
    require(w.isNotEmpty, 'workflow_required', 'At least one workflow must stay on');
    db.setSetting('workflows', jsonEncode(w.toList()));
    ctx.audit(actor, 'settings.workflow', details: {'workflow': workflow, 'on': on});
  }

  void setSetting(Actor actor, String key, String value) {
    actor.require(Perm.settingsManage);
    const editable = {
      'business_name', 'owner_name', 'phone', 'whatsapp', 'email', 'address', 'city', 'ntn', 'strn', 'logo_path',
      'language', 'allow_negative_stock', 'allow_extra_empties', 'default_tax_bp', 'invoice_footer', 'receipt_footer', 'print_header', 'print_thanks', 'print_font_scale', 'sale_tiles',
      'print_size', 'backup_folder', 'backup_daily', 'theme', 'business2_name',
    };
    // 1.4.9: bill design, font and what prints (print_show_*).
    const printKeys = {'print_style_a4', 'print_style_roll', 'print_font', 'print_qr_label', 'print_copies', 'print_layout', 'print_roll_items'};
    require(editable.contains(key) || printKeys.contains(key) || RegExp(r'^print_show_[a-z_]+$').hasMatch(key),
        'not_editable', 'This setting cannot be changed here');
    final old = db.setting(key);
    db.setSetting(key, value);
    ctx.audit(actor, 'settings.change', details: {'key': key, 'old': old, 'new': value});
  }

  /// Saves (or with null removes) the payment QR picture printed on bills
  /// (Printer settings). PNG or JPEG, up to 512 KB, kept in the database.
  void setPrintQr(Actor actor, List<int>? bytes) {
    actor.require(Perm.settingsManage);
    ctx.guardWrite();
    if (bytes == null) {
      db.setSetting('print_qr', null);
    } else {
      final png = bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47;
      final jpg = bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
      require(png || jpg, 'bad_qr', 'The QR must be a PNG or JPEG picture');
      require(bytes.length <= 512 * 1024, 'qr_too_big', 'The QR picture must be smaller than 512 KB');
      db.setSetting('print_qr', base64Encode(bytes));
    }
    ctx.audit(actor, 'settings.print_qr', details: {'bytes': bytes?.length ?? 0});
  }

  /// Saves (or with null removes) the company logo printed on invoices and
  /// receipts. Kept inside the database so it is in every backup.
  void setLogo(Actor actor, List<int>? bytes) {
    actor.require(Perm.settingsManage);
    ctx.guardWrite();
    if (bytes == null) {
      db.setSetting('company_logo', null);
    } else {
      final png = bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47;
      final jpg = bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
      require(png || jpg, 'bad_logo', 'Logo must be a PNG or JPEG picture');
      require(bytes.length <= 512 * 1024, 'logo_too_big', 'Logo must be smaller than 512 KB');
      db.setSetting('company_logo', base64Encode(bytes));
    }
    ctx.audit(actor, 'settings.logo', details: {'bytes': bytes?.length ?? 0});
  }

  Map<String, String?> company() => {
        for (final k in ['business_name', 'owner_name', 'phone', 'whatsapp', 'email', 'address', 'city', 'ntn', 'strn',
          'logo_path', 'business_type', 'language', 'invoice_footer', 'receipt_footer'])
          k: db.setting(k),
      };
}
