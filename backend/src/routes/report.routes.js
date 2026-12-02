import { Router } from 'express';
import { query, resolveBranchId } from '../config/db.js';
import { authenticate, requireRole } from '../middleware/auth.middleware.js';

const router = Router();

// Protect all report routes
router.use('/reports', authenticate, requireRole('owner', 'manager'));

// GET /api/v1/reports/sales-summary
router.get('/reports/sales-summary', async (req, res, next) => {
  try {
    const { branchId, startDate, endDate } = req.query;
    const targetBranchId = await resolveBranchId(branchId);

    let sql = `
      SELECT 
        COUNT(id) AS total_transactions,
        COALESCE(SUM(subtotal), 0) AS total_subtotal,
        COALESCE(SUM(discount_amount), 0) AS total_discount,
        COALESCE(SUM(tax_amount), 0) AS total_tax,
        COALESCE(SUM(total_amount), 0) AS total_sales,
        COALESCE(SUM(total_amount) FILTER (WHERE payment_method = 'cash'), 0) AS cash_sales,
        COALESCE(SUM(total_amount) FILTER (WHERE payment_method = 'kpay'), 0) AS kpay_sales,
        COALESCE(SUM(total_amount) FILTER (WHERE payment_method = 'banking'), 0) AS banking_sales,
        COALESCE(SUM(total_amount) FILTER (WHERE payment_method = 'credit'), 0) AS credit_sales
      FROM sales
      WHERE status = 'completed'
    `;

    const params = [];

    if (targetBranchId) {
      params.push(targetBranchId);
      sql += ` AND branch_id = $${params.length}`;
    }

    if (startDate) {
      params.push(startDate);
      sql += ` AND sold_at >= $${params.length}`;
    }

    if (endDate) {
      params.push(endDate);
      sql += ` AND sold_at <= $${params.length}`;
    }

    const summaryRes = await query(sql, params);

    // Top selling products in this period
    let topProdSql = `
      SELECT si.product_id, si.product_name,
             SUM(si.quantity) AS total_quantity,
             SUM(si.line_total) AS total_revenue
      FROM sale_items si
      JOIN sales s ON si.sale_id = s.id
      WHERE s.status = 'completed'
    `;
    const topProdParams = [];

    if (targetBranchId) {
      topProdParams.push(targetBranchId);
      topProdSql += ` AND s.branch_id = $${topProdParams.length}`;
    }
    if (startDate) {
      topProdParams.push(startDate);
      topProdSql += ` AND s.sold_at >= $${topProdParams.length}`;
    }
    if (endDate) {
      topProdParams.push(endDate);
      topProdSql += ` AND s.sold_at <= $${topProdParams.length}`;
    }

    topProdSql += ' GROUP BY si.product_id, si.product_name ORDER BY total_revenue DESC LIMIT 10';
    const topProdRes = await query(topProdSql, topProdParams);

    res.json({
      success: true,
      data: {
        summary: summaryRes.rows[0],
        topProducts: topProdRes.rows,
      },
    });
  } catch (err) {
    next(err);
  }
});

// GET /api/v1/reports/purchases — အဝယ်စာရင်း အစီရင်ခံစာ (Purchases & Stock-in report)
router.get('/reports/purchases', async (req, res, next) => {
  try {
    const { branchId, vendorId, startDate, endDate } = req.query;
    const targetBranchId = await resolveBranchId(branchId);

    let sql = `
      SELECT 
        COUNT(p.id) AS total_purchases,
        COALESCE(SUM(p.subtotal), 0) AS total_subtotal,
        COALESCE(SUM(p.discount), 0) AS total_discount,
        COALESCE(SUM(p.total_amount), 0) AS total_purchase_amount,
        COALESCE(SUM(p.paid_amount), 0) AS total_paid_amount,
        COALESCE(SUM(p.balance_due), 0) AS total_outstanding_payables
      FROM purchases p
      WHERE 1=1
    `;

    const params = [];

    if (targetBranchId) {
      params.push(targetBranchId);
      sql += ` AND p.branch_id = $${params.length}`;
    }

    if (vendorId) {
      params.push(vendorId);
      sql += ` AND p.vendor_id = $${params.length}`;
    }

    if (startDate) {
      params.push(startDate);
      sql += ` AND p.purchase_date >= $${params.length}`;
    }

    if (endDate) {
      params.push(endDate);
      sql += ` AND p.purchase_date <= $${params.length}`;
    }

    const summaryRes = await query(sql, params);

    // Vendor breakdown
    let vendorBreakdownSql = `
      SELECT v.id AS vendor_id, v.name AS vendor_name,
             COUNT(p.id) AS purchase_count,
             COALESCE(SUM(p.total_amount), 0) AS total_amount,
             COALESCE(SUM(p.paid_amount), 0) AS paid_amount,
             COALESCE(SUM(p.balance_due), 0) AS balance_due
      FROM purchases p
      LEFT JOIN vendors v ON p.vendor_id = v.id
      WHERE 1=1
    `;
    const vendorParams = [];
    if (targetBranchId) {
      vendorParams.push(targetBranchId);
      vendorBreakdownSql += ` AND p.branch_id = $${vendorParams.length}`;
    }
    if (startDate) {
      vendorParams.push(startDate);
      vendorBreakdownSql += ` AND p.purchase_date >= $${vendorParams.length}`;
    }
    if (endDate) {
      vendorParams.push(endDate);
      vendorBreakdownSql += ` AND p.purchase_date <= $${vendorParams.length}`;
    }
    vendorBreakdownSql += ' GROUP BY v.id, v.name ORDER BY total_amount DESC';
    const vendorRes = await query(vendorBreakdownSql, vendorParams);

    res.json({
      success: true,
      data: {
        summary: summaryRes.rows[0],
        vendorBreakdown: vendorRes.rows,
      },
    });
  } catch (err) {
    next(err);
  }
});

// GET /api/v1/reports/expenses — Operating Expenses (OPEX: Payroll + Wastage)
router.get('/reports/expenses', async (req, res, next) => {
  try {
    const { branchId, startDate, endDate, period } = req.query;
    const targetBranchId = await resolveBranchId(branchId);

    // 1. Payroll expenses
    let payrollSql = `
      SELECT 
        COUNT(id) AS payroll_count,
        COALESCE(SUM(basic_salary), 0) AS basic_salary_total,
        COALESCE(SUM(bonus_amount), 0) AS bonus_total,
        COALESCE(SUM(deduction_amount), 0) AS deduction_total,
        COALESCE(SUM(net_salary), 0) AS total_salaries_paid
      FROM payrolls
      WHERE 1=1
    `;
    const payrollParams = [];
    if (targetBranchId) {
      payrollParams.push(targetBranchId);
      payrollSql += ` AND branch_id = $${payrollParams.length}`;
    }
    if (period) {
      payrollParams.push(period);
      payrollSql += ` AND payroll_period = $${payrollParams.length}`;
    }
    if (startDate) {
      payrollParams.push(startDate);
      payrollSql += ` AND payment_date >= $${payrollParams.length}`;
    }
    if (endDate) {
      payrollParams.push(endDate);
      payrollSql += ` AND payment_date <= $${payrollParams.length}`;
    }
    const payrollRes = await query(payrollSql, payrollParams);

    // 2. Wastage expenses
    let wastageSql = `
      SELECT 
        COUNT(id) AS wastage_count,
        COALESCE(SUM(quantity), 0) AS total_items_wasted,
        COALESCE(SUM(cost_impact), 0) AS total_wastage_cost
      FROM wastage_logs
      WHERE 1=1
    `;
    const wastageParams = [];
    if (targetBranchId) {
      wastageParams.push(targetBranchId);
      wastageSql += ` AND branch_id = $${wastageParams.length}`;
    }
    if (startDate) {
      wastageParams.push(startDate);
      wastageSql += ` AND recorded_at >= $${wastageParams.length}`;
    }
    if (endDate) {
      wastageParams.push(endDate);
      wastageSql += ` AND recorded_at <= $${wastageParams.length}`;
    }
    const wastageRes = await query(wastageSql, wastageParams);

    const salariesPaid = Number(payrollRes.rows[0].total_salaries_paid) || 0;
    const wastageCost = Number(wastageRes.rows[0].total_wastage_cost) || 0;
    const totalOpex = salariesPaid + wastageCost;

    res.json({
      success: true,
      data: {
        totalOpex,
        payroll: {
          ...payrollRes.rows[0],
          total_salaries_paid: salariesPaid,
        },
        wastage: {
          ...wastageRes.rows[0],
          total_wastage_cost: wastageCost,
        },
      },
    });
  } catch (err) {
    next(err);
  }
});

// GET /api/v1/reports/stock-balance?asOfDate=YYYY-MM-DD&branchId=...
// Computes historical stock balance as of end-of-day (23:59:59.999+06:30) for any selected date.
router.get('/reports/stock-balance', async (req, res, next) => {
  try {
    const { branchId, asOfDate } = req.query;
    const targetBranchId = await resolveBranchId(branchId);

    // Default to today in Asia/Yangon (+06:30) if omitted
    const yangonNow = new Date(Date.now() + 6.5 * 60 * 60 * 1000);
    const todayStr = yangonNow.toISOString().slice(0, 10);
    const dateStr =
      typeof asOfDate === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(asOfDate.trim())
        ? asOfDate.trim()
        : todayStr;

    const isCurrentOrFuture = dateStr >= todayStr;

    if (isCurrentOrFuture) {
      let currentSql = `
        SELECT
          bi.branch_id,
          bi.product_id,
          COALESCE(bi.stock_quantity, 0) AS stock_quantity,
          COALESCE(bi.approximate_quantity, 0) AS approximate_quantity
        FROM branch_inventories bi
        JOIN branches b ON bi.branch_id = b.id
        JOIN products p ON bi.product_id = p.id
        WHERE b.is_active = TRUE AND p.is_active = TRUE
      `;
      const params = [];
      if (targetBranchId) {
        params.push(targetBranchId);
        currentSql += ` AND bi.branch_id = $${params.length}`;
      }
      const result = await query(currentSql, params);
      return res.json({
        success: true,
        data: {
          asOfDate: dateStr,
          isHistorical: false,
          items: result.rows,
        },
      });
    }

    const endOfDayIso = `${dateStr}T23:59:59.999+06:30`;
    const params = [endOfDayIso, dateStr];
    let branchFilter = '';
    if (targetBranchId) {
      params.push(targetBranchId);
      branchFilter = ` AND b.id = $${params.length}`;
    }

    const historicalSql = `
      WITH sales_after AS (
        SELECT s.branch_id, si.product_id,
               SUM(si.quantity) AS qty,
               SUM(COALESCE(si.approximate_qty, 0)) AS approx_qty
        FROM sale_items si
        JOIN sales s ON si.sale_id = s.id
        WHERE s.status = 'completed' AND s.sold_at > $1::timestamptz
        GROUP BY s.branch_id, si.product_id
      ),
      purchases_after AS (
        SELECT p.branch_id, pi.product_id,
               SUM(pi.quantity) AS qty,
               SUM(COALESCE(pi.approximate_qty, 0)) AS approx_qty
        FROM purchase_items pi
        JOIN purchases p ON pi.purchase_id = p.id
        WHERE p.purchase_date > $2::date
        GROUP BY p.branch_id, pi.product_id
      ),
      transfers_out_after AS (
        SELECT bt.from_branch_id AS branch_id, bti.product_id,
               SUM(COALESCE(bti.sent_quantity, bti.requested_quantity)) AS qty
        FROM branch_transfer_items bti
        JOIN branch_transfers bt ON bti.transfer_id = bt.id
        WHERE bt.status IN ('in_transit', 'received')
          AND COALESCE(bt.dispatched_at, bt.created_at) > $1::timestamptz
        GROUP BY bt.from_branch_id, bti.product_id
      ),
      transfers_in_after AS (
        SELECT bt.to_branch_id AS branch_id, bti.product_id,
               SUM(COALESCE(bti.received_quantity, bti.sent_quantity, bti.requested_quantity)) AS qty
        FROM branch_transfer_items bti
        JOIN branch_transfers bt ON bti.transfer_id = bt.id
        WHERE bt.status = 'received'
          AND COALESCE(bt.received_at, bt.updated_at) > $1::timestamptz
        GROUP BY bt.to_branch_id, bti.product_id
      ),
      wastage_after AS (
        SELECT wl.branch_id, wl.product_id,
               SUM(wl.quantity) AS qty
        FROM wastage_logs wl
        WHERE wl.recorded_at > $1::timestamptz
        GROUP BY wl.branch_id, wl.product_id
      )
      SELECT
        b.id AS branch_id,
        p.id AS product_id,
        GREATEST(
          0,
          COALESCE(bi.stock_quantity, 0)
            + COALESCE(sa.qty, 0)
            - COALESCE(pa.qty, 0)
            + COALESCE(toa.qty, 0)
            - COALESCE(tia.qty, 0)
            + COALESCE(wa.qty, 0)
        ) AS stock_quantity,
        GREATEST(
          0,
          COALESCE(bi.approximate_quantity, 0)
            + COALESCE(sa.approx_qty, 0)
            - COALESCE(pa.approx_qty, 0)
        ) AS approximate_quantity
      FROM branches b
      CROSS JOIN products p
      LEFT JOIN branch_inventories bi ON bi.branch_id = b.id AND bi.product_id = p.id
      LEFT JOIN sales_after sa ON sa.branch_id = b.id AND sa.product_id = p.id
      LEFT JOIN purchases_after pa ON pa.branch_id = b.id AND pa.product_id = p.id
      LEFT JOIN transfers_out_after toa ON toa.branch_id = b.id AND toa.product_id = p.id
      LEFT JOIN transfers_in_after tia ON tia.branch_id = b.id AND tia.product_id = p.id
      LEFT JOIN wastage_after wa ON wa.branch_id = b.id AND wa.product_id = p.id
      WHERE b.is_active = TRUE AND p.is_active = TRUE ${branchFilter}
    `;

    const result = await query(historicalSql, params);
    res.json({
      success: true,
      data: {
        asOfDate: dateStr,
        isHistorical: true,
        items: result.rows,
      },
    });
  } catch (err) {
    next(err);
  }
});

export default router;

