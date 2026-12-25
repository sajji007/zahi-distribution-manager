import '../util/common.dart';

/// Every permission checked by business logic. Services call
/// [Actor.require]; the UI only hides what the actor cannot do.
abstract class Perm {
  static const setup = 'setup.manage';
  static const usersManage = 'users.manage';
  static const settingsManage = 'settings.manage';
  static const productsView = 'products.view';
  static const productsManage = 'products.manage';
  static const pricesView = 'prices.cost.view';
  static const customersView = 'customers.view';
  static const customersManage = 'customers.manage';
  static const customersAll = 'customers.all'; // not limited to assigned customers
  static const suppliersManage = 'suppliers.manage';
  static const purchasesManage = 'purchases.manage';
  static const supplierPay = 'suppliers.pay';
  static const stockView = 'stock.view';
  static const stockManage = 'stock.manage';
  static const stockAdjust = 'stock.adjust';
  static const stockNegative = 'stock.allow_negative';
  static const ordersCreate = 'orders.create';
  static const ordersApprove = 'orders.approve';
  static const salesCreate = 'sales.create';
  static const salesDiscount = 'sales.discount';
  static const priceOverride = 'sales.price_override';
  static const creditOverride = 'sales.credit_override';
  static const salesReturn = 'sales.return';
  static const returnAuthorize = 'sales.return_authorize';
  static const recoveryCreate = 'recovery.create';
  static const refunds = 'refunds.create';
  static const loadingManage = 'loading.manage';
  static const vehiclesManage = 'vehicles.manage';
  static const routesManage = 'routes.manage';
  static const closingSubmit = 'closing.submit';
  static const closingApprove = 'closing.approve';
  static const containersManage = 'containers.manage';
  static const depositsManage = 'deposits.manage';
  static const waterManage = 'water.manage';
  static const expensesCreate = 'expenses.create';
  static const expensesApprove = 'expenses.approve';
  static const accountingView = 'accounting.view';
  static const accountingPost = 'accounting.post';
  static const accountingReverse = 'accounting.reverse';
  static const reportsView = 'reports.view';
  static const reportsFinancial = 'reports.financial';
  static const staffManage = 'staff.manage';
  static const schemesManage = 'schemes.manage';
  static const syncManage = 'sync.manage';
  static const backupManage = 'backup.manage';
  static const licenseManage = 'license.manage';
  static const auditView = 'audit.view';
  static const exportData = 'data.export';
  // 1.2: field team, dispatch and cloud.
  static const visitsCreate = 'visits.create';
  static const dispatchManage = 'dispatch.manage';
  static const deliveryRun = 'delivery.run';
  static const teamView = 'team.view';
  static const cloudManage = 'cloud.manage';
  // 1.4.5: company totals (udhaar, recovery, sale) and dashboards; staff see only each shop's own balance.
  static const totalsView = 'totals.view';
  /// Approve taking damaged, expired or missing stock off the books.
  static const stockLossApprove = 'stock.loss_approve';

  /// 1.4.19 (his ask): see what a customer owes. Without it a user sees the
  /// customers but no balance, statement or previous balance on bills. Every
  /// role that sees customers has it; it is unticked for single users.
  static const balanceView = 'customers.balance';

  /// Added in 1.4.5; merged into the built-in roles of older companies.
  static const added146 = <String, List<String>>{'Owner': [stockLossApprove], 'Administrator': [stockLossApprove], 'Manager': [stockLossApprove]};
  /// 1.4.8: company totals only for Owner and Administrator (his rule);
  /// taken once from the built-in Manager and Accountant roles.
  static const removed148 = <String, List<String>>{'Manager': [totalsView], 'Accountant': [totalsView]};
  static const added145 = <String, List<String>>{
    'Owner': [totalsView],
    'Administrator': [totalsView],
  };

  /// Added in 1.2; merged into the built-in roles of older companies.
  static const added12 = <String, List<String>>{
    'Owner': [visitsCreate, dispatchManage, deliveryRun, teamView, cloudManage],
    'Administrator': [visitsCreate, dispatchManage, deliveryRun, teamView, cloudManage],
    'Manager': [visitsCreate, dispatchManage, teamView],
    'Salesman': [visitsCreate],
    'Delivery Driver': [deliveryRun],
  };

  static const all = <String>[
    setup, usersManage, settingsManage, productsView, productsManage, pricesView,
    customersView, balanceView, customersManage, customersAll, suppliersManage, purchasesManage,
    supplierPay, stockView, stockManage, stockAdjust, stockNegative, ordersCreate,
    ordersApprove, salesCreate, salesDiscount, priceOverride, creditOverride,
    salesReturn, returnAuthorize, recoveryCreate, refunds, loadingManage,
    vehiclesManage, routesManage, closingSubmit, closingApprove, containersManage,
    depositsManage, waterManage, expensesCreate, expensesApprove, accountingView,
    accountingPost, accountingReverse, reportsView, reportsFinancial, staffManage,
    schemesManage, syncManage, backupManage, licenseManage, auditView, exportData,
    visitsCreate, dispatchManage, deliveryRun, teamView, cloudManage, totalsView, stockLossApprove,
  ];
}

/// Default roles created at setup. Owners can add custom roles.
class DefaultRoles {
  static const owner = 'Owner';
  static const admin = 'Administrator';
  static const manager = 'Manager';
  static const accountant = 'Accountant';
  static const warehouse = 'Warehouse Keeper';
  static const salesman = 'Salesman';
  static const driver = 'Delivery Driver';
  static const cashier = 'Cashier';
  static const orderBooker = 'Order Booker';

  static Map<String, List<String>> get definitions => {
        owner: Perm.all,
        admin: Perm.all.where((p) => p != Perm.licenseManage).toList(),
        manager: [
          Perm.productsView, Perm.productsManage, Perm.pricesView, Perm.customersView, Perm.balanceView,
          Perm.customersManage, Perm.customersAll, Perm.suppliersManage, Perm.purchasesManage,
          Perm.stockView, Perm.stockManage, Perm.stockAdjust, Perm.ordersCreate, Perm.ordersApprove,
          Perm.salesCreate, Perm.salesDiscount, Perm.priceOverride, Perm.creditOverride,
          Perm.salesReturn, Perm.returnAuthorize, Perm.recoveryCreate, Perm.refunds,
          Perm.loadingManage, Perm.vehiclesManage, Perm.routesManage, Perm.closingSubmit,
          Perm.closingApprove, Perm.containersManage, Perm.depositsManage, Perm.waterManage,
          Perm.expensesCreate, Perm.expensesApprove, Perm.reportsView, Perm.staffManage,
          Perm.schemesManage, Perm.syncManage, Perm.exportData, Perm.visitsCreate, Perm.dispatchManage, Perm.teamView,
          Perm.stockLossApprove,
        ],
        accountant: [
          Perm.productsView, Perm.pricesView, Perm.customersView, Perm.balanceView, Perm.customersAll,
          Perm.supplierPay, Perm.recoveryCreate, Perm.refunds, Perm.closingApprove,
          Perm.expensesCreate, Perm.expensesApprove, Perm.accountingView, Perm.accountingPost,
          Perm.accountingReverse, Perm.reportsView, Perm.reportsFinancial, Perm.depositsManage,
          Perm.auditView, Perm.exportData, Perm.backupManage,
        ],
        warehouse: [
          Perm.productsView, Perm.stockView, Perm.stockManage, Perm.stockAdjust,
          Perm.loadingManage, Perm.containersManage, Perm.purchasesManage, Perm.reportsView,
        ],
        salesman: [
          Perm.productsView, Perm.customersView, Perm.balanceView, Perm.ordersCreate, Perm.salesCreate,
          Perm.recoveryCreate, Perm.expensesCreate, Perm.closingSubmit, Perm.salesReturn,
          Perm.containersManage, Perm.visitsCreate,
        ],
        driver: [
          Perm.productsView, Perm.customersView, Perm.balanceView, Perm.salesCreate, Perm.recoveryCreate,
          Perm.expensesCreate, Perm.closingSubmit, Perm.containersManage, Perm.deliveryRun,
        ],
        // Pre-sales: visits shops on the route, books orders and collects
        // payments. Does not sell from a vehicle or deliver.
        orderBooker: [
          Perm.productsView, Perm.customersView, Perm.balanceView, Perm.customersManage, Perm.ordersCreate, Perm.recoveryCreate,
          Perm.visitsCreate, Perm.expensesCreate,
        ],
        cashier: [
          Perm.productsView, Perm.customersView, Perm.balanceView, Perm.customersAll, Perm.salesCreate,
          Perm.recoveryCreate, Perm.reportsView,
        ],
      };
}

/// The user performing an action, with resolved permissions and scope.
class Actor {
  final String userId;
  final String displayName;
  final String roleName;
  final Set<String> permissions;
  final String? staffId;
  final String? deviceId;

  /// When true the actor can only touch customers assigned to their staff id
  /// or to routes they are assigned to.
  bool get scopeRestricted => !permissions.contains(Perm.customersAll);

  Actor({
    required this.userId,
    required this.displayName,
    required this.roleName,
    required this.permissions,
    this.staffId,
    this.deviceId,
  });

  /// Internal actor used by migrations, setup and sync replay inside the office.
  factory Actor.system() => Actor(
      userId: 'system', displayName: 'System', roleName: 'System', permissions: Perm.all.toSet());

  bool can(String perm) => permissions.contains(perm);

  void require(String perm) {
    if (!can(perm)) throw PermissionDenied(perm);
  }

  Actor withDevice(String? device) => Actor(
      userId: userId, displayName: displayName, roleName: roleName,
      permissions: permissions, staffId: staffId, deviceId: device);
}
