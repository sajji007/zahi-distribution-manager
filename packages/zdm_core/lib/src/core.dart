import 'accounting/ledger.dart';
import 'accounting/settle.dart';
import 'containers/containers.dart';
import 'field/field_team.dart';
import 'context.dart';
import 'db/database.dart';
import 'inventory/products.dart';
import 'inventory/stock.dart';
import 'parties/parties.dart';
import 'purchases/purchases.dart';
import 'sales/attachments.dart';
import 'sales/orders.dart';
import 'sales/sales.dart';
import 'sales/schemes.dart';
import 'util/common.dart';
import 'vehicles/vehicles.dart';
import 'water/water.dart';
import 'security/auth.dart';
import 'staff/commission.dart';
import 'setup/setup.dart';
import 'setup/sheet_import.dart';
import 'reports/reports.dart';
import 'print/documents.dart';
import 'backup/backup.dart';
import 'security/permissions.dart';
import 'package:zdm_license/zdm_license.dart';

/// Wires every business service over one database. The Flutter app,
/// tests and the sync engine all go through this object, so business
/// rules live in one place and never in the UI.
class ZdmCore {
  final ZdmDatabase db;
  final Ctx ctx;
  late final Ledger ledger;
  late final SettleService settle;
  late final ProductService products;
  late final StockService stock;
  late final ContainerService containers;
  late final CustomerService customers;
  late final SupplierService suppliers;
  late final StaffService staff;
  late final RouteService routes;
  late final PurchaseService purchases;
  late final SchemeService schemes;
  late final SalesService sales;
  late final OrderService orders;
  late final AttachmentService attachments;
  late final VehicleService vehicles;
  late final ExpenseService expenses;
  late final WaterService water;
  late final UserService users;
  late final CommissionService commissions;
  late final SetupService setup;
  late final ReportService reports;
  late final PrintService printing;
  late final BackupService backups;
  late final VisitService visits;
  late final DispatchService dispatch;
  late final TeamService team;
  late final SheetImport sheetImport;

  /// Offline license and trial. The app calls [refreshLicense] at start,
  /// after login and every hour; until then writes are allowed.
  late final LicenseGuard license;

  ZdmCore._(this.db, this.ctx, String publicKey) {
    license = LicenseGuard(store: _DbLicenseStore(db), verifier: LicenseVerifier(publicKey), deviceId: ctx.deviceId,
        now: () => ctx.clock.nowUtc());
    ctx.writeBlockReason = license.writeBlockReason;
    ctx.deviceLimit = license.deviceLimit;
    ctx.licensedModules = license.licensedModules;
    ledger = Ledger(ctx);
    settle = SettleService(ctx, ledger);
    products = ProductService(ctx);
    stock = StockService(ctx, ledger);
    containers = ContainerService(ctx, ledger);
    customers = CustomerService(ctx, ledger);
    suppliers = SupplierService(ctx, ledger);
    staff = StaffService(ctx, ledger);
    routes = RouteService(ctx);
    purchases = PurchaseService(ctx, ledger, products, stock);
    schemes = SchemeService(ctx);
    sales = SalesService(ctx, ledger, products, stock, customers, schemes, containers);
    orders = OrderService(ctx, sales, stock, customers);
    vehicles = VehicleService(ctx, ledger, stock, products, containers);
    expenses = ExpenseService(ctx, ledger);
    water = WaterService(ctx, ledger, stock, products, containers, sales, orders, customers);
    users = UserService(ctx);
    commissions = CommissionService(ctx, ledger);
    setup = SetupService(ctx, users, stock);
    reports = ReportService(ctx, ledger, stock, customers, commissions);
    printing = PrintService(ctx, vehicles, customers.balance);
    backups = BackupService(ctx);
    attachments = AttachmentService(ctx);
    visits = VisitService(ctx, customers);
    dispatch = DispatchService(ctx, vehicles, orders);
    team = TeamService(ctx);
    sheetImport = SheetImport(ctx, customers, routes, products);
    // Filled returnable containers (e.g. 19L bottles) follow product stock.
    stock.containerHook = (txnId, txnType, typeId, from, to, qty) => containers.move(
          txnId: txnId, txnType: 'stock_$txnType', typeId: typeId,
          from: from == null ? Holder.newStock : Holder.location(from, 'full'),
          to: to == null ? Holder.lost : Holder.location(to, 'full'),
          qty: qty, allowNegative: true, date: ctx.today());
  }

  /// Opens (or creates) a company database and seeds system data.
  factory ZdmCore.open(ZdmDatabase db, {Clock? clock, String? deviceId, String? licensePublicKey}) {
    var dev = deviceId ?? db.setting('device_id');
    if (dev == null) {
      dev = Ids.newId();
      db.setSetting('device_id', dev);
    }
    final core = ZdmCore._(db, Ctx(db, clock ?? SystemClock(), dev),
        licensePublicKey ?? const String.fromEnvironment('ZDM_LICENSE_PUBLIC_KEY'));
    core._seed();
    return core;
  }

  void _seed() {
    db.tx(() {
      ledger.seedDefaults();
      ledger.repairOldMoney();
      expenses.seedCategories();
      users.seedRoles();
      users.markRolesUpgraded();
      for (final t in ['damaged', 'expired', 'in_transit']) {
        stock.systemLocation(t);
      }
    });
  }

  Future<LicenseState> refreshLicense() => license.refresh();

  /// Saves a license pasted by the owner.
  Future<License> activateLicense(Actor actor, String text) async {
    actor.require(Perm.licenseManage);
    final l = await license.activate(text);
    ctx.audit(actor, 'license.activate', details: {'license': l.id, 'plan': l.plan, 'expires': l.expiresAt?.toIso8601String()});
    return l;
  }
}

class _DbLicenseStore implements LicenseStore {
  final ZdmDatabase db;
  _DbLicenseStore(this.db);
  @override
  String? get(String key) => db.setting(key);
  @override
  void set(String key, String value) => db.setSetting(key, value);
  DateTime? _at(String sql) {
    final v = db.one(sql)?.values.first as String?;
    return v == null ? null : DateTime.tryParse(v)?.toUtc();
  }

  @override
  DateTime? earliestActivity() => _at('SELECT MIN(at) FROM audit_log');
  @override
  DateTime? latestActivity() => _at('SELECT MAX(at) FROM audit_log');
}
