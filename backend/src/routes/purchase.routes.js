import { Router } from 'express';
import { pool, query, resolveBranchId, resolveProductId } from '../config/db.js';
import { authenticate, requireDeletePermission, requireRole } from '../middleware/auth.middleware.js';

const router = Router();
const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

async function fetchPurchaseWithItems(executor, whereClause, param) {
  const headerRes = await executor.query(
    `SELECT p.*,
            v.name AS vendor_name,
            v.phone AS vendor_phone,
            b.name AS branch_name,
            u.name AS created_by_name
     FROM purchases p
     LEFT JOIN vendors v ON p.vendor_id = v.id
     LEFT JOIN branches b ON p.branch_id = b.id
     LEFT JOIN users u ON p.created_by = u.id
     WHERE ${whereClause}
     LIMIT 1`,
    [param]
  );

  if (headerRes.rows.length === 0) return null;
  const header = headerRes.rows[0];

  const itemsRes = await executor.query(
    `SELECT pi.*, p.sku, p.barcode, COALESCE(p.unit_of_measure, 'piece') AS unit_of_measure
     FROM purchase_items pi
     LEFT JOIN products p ON pi.product_id = p.id
     WHERE pi.purchase_id = $1
     ORDER BY pi.product_name_snapshot ASC`,
    [header.id]
  );

  return {
    ...header,
    items: itemsRes.rows,
  };
}

// Protect all purchase routes
router.use('/purchases', authenticate);

// GET /api/v1/purchases — list purchases
router.get('/purchases', async (req, res, next) => {
  try {
    const { branchId, vendorId, paymentStatus, startDate, endDate, search } = req.query;
    const targetBranchId = await resolveBranchId(branchId);

    let sql = `
      SELECT p.*,
             v.name AS vendor_name,
             v.phone AS vendor_phone,
             b.name AS branch_name,
             u.name AS created_by_name,
             COUNT(pi.id) AS item_count,
             COALESCE(
               json_agg(
                 json_build_object(
                   'id', pi.id,
                   'product_id', pi.product_id,
                   'product_name_snapshot', pi.product_name_snapshot,
                   'quantity', pi.quantity,
                   'approximate_qty', pi.approximate_qty,
                   'unit_of_measure', COALESCE(pr.unit_of_measure, 'piece'),
                   'unit_cost', pi.unit_cost
                 )
               ) FILTER (WHERE pi.id IS NOT NULL),
               '[]'::json
             ) AS items
      FROM purchases p
      LEFT JOIN vendors v ON p.vendor_id = v.id
      LEFT JOIN branches b ON p.branch_id = b.id
      LEFT JOIN users u ON p.created_by = u.id
      LEFT JOIN purchase_items pi ON p.id = pi.purchase_id
      LEFT JOIN products pr ON pi.product_id = pr.id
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

    if (paymentStatus) {
      params.push(paymentStatus);
      sql += ` AND p.payment_status = $${params.length}::purchase_payment_status`;
    }

    if (startDate) {
      params.push(startDate);
      sql += ` AND p.purchase_date >= $${params.length}`;
    }

    if (endDate) {
      params.push(endDate);
      sql += ` AND p.purchase_date <= $${params.length}`;
    }

    if (search) {
      params.push(`%${search}%`);
      sql += ` AND (p.purchase_no ILIKE $${params.length} OR v.name ILIKE $${params.length})`;
    }

    sql += ' GROUP BY p.id, v.name, v.phone, b.name, u.name ORDER BY p.purchase_date DESC, p.created_at DESC';

    const result = await query(sql, params);
    res.json({ success: true, data: result.rows });
  } catch (err) {
    next(err);
  }
});

// GET /api/v1/purchases/:id — get purchase with items
router.get('/purchases/:id', async (req, res, next) => {
  try {
    const { id } = req.params;

    const purchaseRes = await query(
      `SELECT p.*,
              v.name AS vendor_name,
              v.phone AS vendor_phone,
              v.address AS vendor_address,
              b.name AS branch_name,
              u.name AS created_by_name
       FROM purchases p
       LEFT JOIN vendors v ON p.vendor_id = v.id
       LEFT JOIN branches b ON p.branch_id = b.id
       LEFT JOIN users u ON p.created_by = u.id
       WHERE p.id = $1`,
      [id]
    );

    if (purchaseRes.rows.length === 0) {
      return res.status(404).json({ success: false, message: 'Purchase not found' });
    }

    const itemsRes = await query(
      `SELECT pi.*, p.sku, p.barcode, COALESCE(p.unit_of_measure, 'piece') AS unit_of_measure
       FROM purchase_items pi
       LEFT JOIN products p ON pi.product_id = p.id
       WHERE pi.purchase_id = $1
       ORDER BY pi.product_name_snapshot ASC`,
      [id]
    );

    res.json({
      success: true,
      data: {
        ...purchaseRes.rows[0],
        items: itemsRes.rows,
      },
    });
  } catch (err) {
    next(err);
  }
});

// POST /api/v1/purchases — create purchase order with items (idempotent via clientRequestId)
router.post('/purchases', requireRole('owner', 'manager'), async (req, res, next) => {
  const client = await pool.connect();
  try {
    const {
      branchId,
      vendorId,
      purchaseDate,
      discount = 0,
      paidAmount = 0,
      notes,
      items, // [{ productId, quantity, unitCost }]
      autoApplyToInventory = false,
      clientRequestId,
    } = req.body;

    const normalizedRequestId =
      typeof clientRequestId === 'string' && clientRequestId.trim().length > 0
        ? clientRequestId.trim().slice(0, 80)
        : null;

    const targetBranchId = await resolveBranchId(branchId);

    if (!targetBranchId || !items || !Array.isArray(items) || items.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'branchId and a non-empty items array are required',
      });
    }

    await client.query('BEGIN');

    // Serialize concurrent identical clientRequestId retries and check idempotency first
    if (normalizedRequestId) {
      await client.query(`SELECT pg_advisory_xact_lock(hashtext('po_req_' || $1))`, [normalizedRequestId]);
      const existing = await fetchPurchaseWithItems(client, 'p.client_request_id = $1', normalizedRequestId);
      if (existing) {
        await client.query('COMMIT');
        return res.status(200).json({
          success: true,
          alreadyExisted: true,
          data: existing,
          message: 'Purchase already recorded',
        });
      }
    }

    // 1. Calculate totals
    let subtotal = 0;
    const computedItems = [];

    for (const item of items) {
      const resolvedProdId = (await resolveProductId(item.productId)) || item.productId;
      const prodRes = await client.query(
        `SELECT name, COALESCE(unit_of_measure, 'piece') AS unit_of_measure FROM products WHERE id = $1`,
        [resolvedProdId]
      );
      const prodName = prodRes.rows[0]?.name || item.productName || 'Product';
      const prodUnit = prodRes.rows[0]?.unit_of_measure || 'piece';
      const qty = Number(item.quantity) || 0;
      const cost = Number(item.unitCost) || 0;
      const rawApprox = item.approximateQty ?? item.approximate_qty;
      const approxQty =
        rawApprox !== undefined && rawApprox !== null && rawApprox !== ''
          ? Math.max(0, Math.round(Number(rawApprox) || 0))
          : null;
      const lineTotal = qty * cost;
      subtotal += lineTotal;

      computedItems.push({
        productId: resolvedProdId,
        productName: prodName,
        unitOfMeasure: prodUnit,
        quantity: qty,
        approximateQty: approxQty,
        unitCost: cost,
        totalCost: lineTotal,
      });
    }

    const discountAmount = Number(discount) || 0;
    const totalAmount = Math.max(0, subtotal - discountAmount);
    const initialPaid = Number(paidAmount) || 0;

    let paymentStatus = 'unpaid';
    if (initialPaid >= totalAmount && totalAmount > 0) {
      paymentStatus = 'paid';
    } else if (initialPaid > 0) {
      paymentStatus = 'partial';
    }

    // 2. Generate collision-proof purchase number with advisory transaction lock
    const dateStr = new Date().toISOString().slice(0, 10).replace(/-/g, '');
    await client.query(`SELECT pg_advisory_xact_lock(hashtext('po_seq_' || $1))`, [dateStr]);
    const countRes = await client.query(
      `SELECT COALESCE(MAX(CAST(SUBSTRING(purchase_no FROM '[0-9]+$') AS INTEGER)), 0) + 1 AS next_seq
       FROM purchases
       WHERE purchase_no ~ $1`,
      [`^PO-${dateStr}-[0-9]+$`]
    );
    const seq = String(countRes.rows[0].next_seq).padStart(4, '0');
    const purchaseNo = `PO-${dateStr}-${seq}`;

    const validVendorId = vendorId && UUID_REGEX.test(String(vendorId)) ? String(vendorId) : null;

    // 3. Insert purchase header
    const purchaseInsertSql = `
      INSERT INTO purchases (
        purchase_no, branch_id, vendor_id, purchase_date,
        subtotal, discount, total_amount, paid_amount,
        payment_status, notes, client_request_id, created_by
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::purchase_payment_status, $10, $11, $12)
      RETURNING *
    `;

    const purchaseRes = await client.query(purchaseInsertSql, [
      purchaseNo,
      targetBranchId,
      validVendorId,
      purchaseDate ? new Date(purchaseDate) : new Date(),
      subtotal,
      discountAmount,
      totalAmount,
      initialPaid,
      paymentStatus,
      notes || null,
      normalizedRequestId,
      req.user.id,
    ]);

    const createdPurchase = purchaseRes.rows[0];

    // 4. Insert purchase items
    const savedItems = [];
    for (const item of computedItems) {
      const itemRes = await client.query(
        `INSERT INTO purchase_items (
          purchase_id, product_id, product_name_snapshot, quantity, approximate_qty, unit_cost
        ) VALUES ($1, $2, $3, $4, $5, $6)
        RETURNING *`,
        [createdPurchase.id, item.productId, item.productName, item.quantity, item.approximateQty, item.unitCost]
      );
      savedItems.push({ ...itemRes.rows[0], unit_of_measure: item.unitOfMeasure });
    }

    // 5. If requested, apply to inventory immediately
    if (autoApplyToInventory) {
      await client.query('SELECT apply_purchase_to_inventory($1)', [createdPurchase.id]);
    }

    await client.query('COMMIT');

    const fullPurchase = await fetchPurchaseWithItems(pool, 'p.id = $1', createdPurchase.id);

    res.status(201).json({
      success: true,
      data: fullPurchase || {
        ...createdPurchase,
        items: savedItems,
      },
      message: 'Purchase created successfully',
    });
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    if (err.code === '23505' && req.body?.clientRequestId) {
      try {
        const existing = await fetchPurchaseWithItems(
          pool,
          'p.client_request_id = $1',
          String(req.body.clientRequestId).trim().slice(0, 80)
        );
        if (existing) {
          return res.status(200).json({
            success: true,
            alreadyExisted: true,
            data: existing,
            message: 'Purchase already recorded',
          });
        }
      } catch {
        // Fall through to global error handler
      }
    }
    next(err);
  } finally {
    client.release();
  }
});

// POST /api/v1/purchases/:id/confirm — apply purchase items to inventory
router.post('/purchases/:id/confirm', requireRole('owner', 'manager'), async (req, res, next) => {
  const client = await pool.connect();
  try {
    const { id } = req.params;

    await client.query('BEGIN');

    const purchaseRes = await client.query('SELECT * FROM purchases WHERE id = $1', [id]);
    if (purchaseRes.rows.length === 0) {
      await client.query('ROLLBACK');
      return res.status(404).json({ success: false, message: 'Purchase not found' });
    }

    // Call stored procedure to update stock and cost price
    await client.query('SELECT apply_purchase_to_inventory($1)', [id]);

    await client.query('COMMIT');

    res.json({
      success: true,
      message: 'Purchase inventory applied and product cost prices updated successfully',
    });
  } catch (err) {
    await client.query('ROLLBACK');
    next(err);
  } finally {
    client.release();
  }
});

// PATCH /api/v1/purchases/:id/pay — record payment against balance
router.patch('/purchases/:id/pay', requireRole('owner', 'manager'), async (req, res, next) => {
  try {
    const { id } = req.params;
    const { paymentAmount } = req.body;

    const amount = Number(paymentAmount);
    if (!amount || amount <= 0) {
      return res.status(400).json({ success: false, message: 'A positive payment amount is required' });
    }

    const checkRes = await query('SELECT * FROM purchases WHERE id = $1', [id]);
    if (checkRes.rows.length === 0) {
      return res.status(404).json({ success: false, message: 'Purchase not found' });
    }

    const current = checkRes.rows[0];
    const newPaid = Number(current.paid_amount) + amount;
    const total = Number(current.total_amount);

    let newStatus = 'partial';
    if (newPaid >= total) {
      newStatus = 'paid';
    } else if (newPaid <= 0) {
      newStatus = 'unpaid';
    }

    const result = await query(
      `UPDATE purchases
       SET paid_amount = $1, payment_status = $2::purchase_payment_status, updated_at = NOW()
       WHERE id = $3
       RETURNING *`,
      [newPaid, newStatus, id]
    );

    res.json({
      success: true,
      data: result.rows[0],
      message: 'Payment recorded successfully',
    });
  } catch (err) {
    next(err);
  }
});

// DELETE /api/v1/purchases/:id — void/delete purchase invoice and revert branch stock
router.delete('/purchases/:id', requireRole('owner', 'manager'), requireDeletePermission, async (req, res, next) => {
  const client = await pool.connect();
  try {
    const { id } = req.params;
    const isUuid = UUID_REGEX.test(id);

    const lookupRes = await client.query(
      isUuid
        ? 'SELECT id, purchase_no, branch_id FROM purchases WHERE id = $1 OR purchase_no = $1 LIMIT 1'
        : 'SELECT id, purchase_no, branch_id FROM purchases WHERE purchase_no = $1 LIMIT 1',
      [id]
    );

    if (lookupRes.rows.length === 0) {
      return res.status(404).json({ success: false, message: 'Purchase not found' });
    }

    const purchase = lookupRes.rows[0];

    await client.query('BEGIN');

    const itemsRes = await client.query(
      'SELECT product_id, quantity, COALESCE(approximate_qty, 0) AS approximate_qty FROM purchase_items WHERE purchase_id = $1',
      [purchase.id]
    );

    for (const item of itemsRes.rows) {
      if (item.product_id && Number(item.quantity) > 0 && purchase.branch_id) {
        await client.query(
          `UPDATE branch_inventories
           SET stock_quantity = GREATEST(0, stock_quantity - $1),
               approximate_quantity = GREATEST(0, approximate_quantity - COALESCE($4, 0)),
               updated_at = NOW()
           WHERE branch_id = $2 AND product_id = $3`,
          [item.quantity, purchase.branch_id, item.product_id, item.approximate_qty || 0]
        );
      }
    }

    await client.query('DELETE FROM purchases WHERE id = $1', [purchase.id]);
    await client.query('COMMIT');

    res.json({
      success: true,
      message: `အဝယ်ဘောင်ချာ #${purchase.purchase_no} ကို ပယ်ဖျက်ပြီး ပစ္စည်းလက်ကျန်များကို ပြန်လည်နှုတ်ယူပြီးပါပြီ။`,
      data: { id: purchase.id, purchaseNo: purchase.purchase_no },
    });
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    next(err);
  } finally {
    client.release();
  }
});

export default router;

