# Walkthrough: goods receipt

This follows the design's example app from configuration to a corrected posting. It uses two catalogs, one document, one register and one journal.

> The metadata here is shown as tables because the design doesn't fix a file format for metadata yet. The API calls are illustrative.

## 1. Configure the app `store`

**Catalogs**

| Catalog | Attributes |
|---|---|
| `Product` | `name: string` |
| `Warehouse` | `name: string` |

**Register `InventoryBalance`**

| Property | Value |
|---|---|
| kind | `balance` |
| dimensions | `item` (→ Product), `warehouse` (→ Warehouse) |
| facts | `quantity`, `amount` |
| granularity | `day` |

**Document `GoodsReceipt`**

| Attribute | Type |
|---|---|
| `date` | `dateTime` (built in and required; also the `timestamp` of its movements) |
| `warehouse` | `reference` → Warehouse, view column `name` |
| `lines` | `table`: `item` (reference → Product), `quantity: number`, `amount: number` |

**Movement script** (`processor`):

```js
function post(doc, ctx) {
  return doc.lines.map((l, i) => ({
    register: "InventoryBalance",
    dimensions: { item: l.item, warehouse: doc.warehouse },
    facts: { quantity: l.quantity, amount: l.amount },
    line: i + 1,
  }));
}
```

**Journal `Receipts`** lists `GoodsReceipt` documents with columns date, warehouse and total.

**Deploy** the app. With the SQLite adapter, this creates the `InventoryBalance` table.

## 2. Create and save a receipt

```
POST /v2/apps/store/documents/GoodsReceipt      → revision 1, event saved, state unposted
PUT  /v2/apps/store/documents/GoodsReceipt/0193a1f2 → body { expectedRevision: 1, ... } → revision 2
```

The create assigns the document a UUIDv7 id (here shortened to `0193a1f2`; a client may also supply it) and a number such as `GR-2026-000001`, which is the first receipt of 2026. The number changes only if the date moves to another year. Each revision gets an internal `at` timestamp (UTC, set by the server). The `GoodsReceipt` metadata defines the prefix `GR` (illustrative).

If a colleague saved revision 2 first, the second save gets `revision_conflict`.

## 3. Dry run, then post

```
POST /v2/apps/store/documents/GoodsReceipt/0193a1f2/dry-run   → movements shown, nothing written
POST /v2/apps/store/documents/GoodsReceipt/0193a1f2/post
```

Inside the engine:

1. Lock the document; the state is `unposted` and its date is not before the app's lock date (otherwise `period_closed`).
2. Run the script on revision 2, producing two rows in memory.
3. Validate the rows against `InventoryBalance`.
4. Create posting `p-1` with status `pending` and registers `[InventoryBalance]`.
5. Write the two rows, tagged `p-1`, each with the document's date and time as its `timestamp`, and the document's id, type and number. They are still invisible.
6. Set `p-1` to `committed`. The rows are now visible.
7. Update the stored balance of each item in the warehouse.
8. Append revision 3: `event: posted`, `state: posted`, `postingId: p-1`.

`GET /registers/InventoryBalance/balance?at=...` now includes the received quantities.

## 4. Correct a mistake

The document is read-only while posted. To fix a quantity:

```
POST .../0193a1f2/unpost        → p-1 retiring (rows invisible) → totals updated → revision 4 unposted → rows deleted, p-1 retired
PUT  .../0193a1f2               → { expectedRevision: 4, ... } → revision 5 saved
POST .../0193a1f2/post          → posting p-2 … → revision 6 posted
```

If the accountant has moved the app's lock date past the receipt's date (`PUT /settings/lock-date`), the unpost, save and post above are all rejected with `period_closed`. Corrections then go into an open period as a new document.

## 5. When posting fails

Suppose a goods *issue* document's script calls `ctx.fail("Insufficient stock for Bolt")`:

- The posting goes `pending → failed → rolledBack`. Nothing was written, or anything written is deleted.
- A revision with `event: post_failed` and that reason is appended.
- The document stays `unposted`. The user sees the reason in its history, fixes the document and posts again.

## 6. When the server crashes

If the server stops after step 6 but before step 8, recovery at startup finds `p-1` committed with no `posted` revision. It finishes the stored balances and appends the revision. If it stops during step 5, recovery finds `p-1` pending, deletes its rows, marks it `rolledBack`, and appends `post_failed` with reason `"interrupted"`.
