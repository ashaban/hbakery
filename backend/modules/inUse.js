/**
 * What still refers to a settings record, so a delete can be refused with a
 * reason the user can act on instead of a database constraint error.
 *
 * Each check counts one kind of record. Order matters: the most useful
 * reason comes first.
 */
const count = (table, column) => `SELECT COUNT(*)::int AS n FROM ${table} WHERE ${column} = $1`;

const CHECKS = {
  item: [
    [`SELECT COUNT(DISTINCT product_id)::int AS n FROM (
        SELECT product_id FROM product_item WHERE item_id = $1
        UNION ALL
        SELECT g.product_id FROM product_item_option o
          JOIN product_item_group g ON g.id = o.group_id WHERE o.item_id = $1
      ) recipes`, "product recipe", "product recipes"],
    [count("product", "labour_item_id"), "product's labour rate", "products' labour rates"],
    [count("itempurchase", "item_id"), "purchase", "purchases"],
    [`SELECT COUNT(*)::int AS n FROM product_production pp
       WHERE pp.base_ingredient_id = $1
          OR EXISTS (SELECT 1 FROM product_production_item i
                      WHERE i.production_id = pp.id AND i.item_id = $1)`,
      "production", "productions"],
    [count("item_ledger", "item_id"), "stock movement", "stock movements"],
  ],
  itemunit: [[count("item", "unit_id"), "ingredient", "ingredients"]],
  product: [
    [count("product_production", "product_id"), "production", "productions"],
    [count("sale_item", "product_id"), "sale", "sales"],
    [count("stock_transfer_item", "product_id"), "stock transfer", "stock transfers"],
    [count("product_out_item", "product_id"), "give out", "give outs"],
    [count("customer_order_item", "product_id"), "customer order", "customer orders"],
    [`SELECT ((SELECT COUNT(*) FROM production_plan_item WHERE product_id = $1)
            + (SELECT COUNT(*) FROM production_plan_staff_split WHERE product_id = $1))::int AS n`,
      "production plan entry", "production plan entries"],
    [count("stock_quality_adjustment", "product_id"), "quality adjustment", "quality adjustments"],
    [count("product_ledger", "product_id"), "stock movement", "stock movements"],
  ],
  roles: [
    [`SELECT COUNT(*)::int AS n FROM users u
       WHERE u.role = $1
          OR EXISTS (SELECT 1 FROM user_roles r WHERE r.user_id = u.id AND r.role_id = $1)`,
      "user", "users"],
  ],
};

/** A sentence saying why it cannot be deleted, or null when nothing uses it. */
async function whyInUse(client, table, id, name) {
  const uses = [];
  for (const [sql, one, many] of CHECKS[table]) {
    const { rows } = await client.query(sql, [id]);
    const n = rows[0].n;
    if (n) uses.push(`${n.toLocaleString("en-US")} ${n === 1 ? one : many}`);
  }
  if (!uses.length) return null;
  const list = uses.length > 1 ? `${uses.slice(0, -1).join(", ")} and ${uses.at(-1)}` : uses[0];
  return `${name} can't be deleted because it is used by ${list}.`;
}

/** Postgres saying something still refers to the row (foreign key). */
const isStillReferenced = (err) => err.code === "23503";

module.exports = { whyInUse, isStillReferenced };
