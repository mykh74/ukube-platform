# Core concepts

## The building blocks

| Concept | Shape | What it is | Example |
|---|---|---|---|
| **Tenant** | Owner | A customer of the platform. It owns its apps and their configurations. Shared data spaces and configuration packages between tenants are planned post-MVP. | `acme` |
| **App** | Container | One configured application of a tenant. All metadata and data are scoped to `(tenant, app)`. Apps are isolated from each other in data and in transactions: nothing reads, writes, posts or locks across apps. | `store` |
| **Catalog** | JSON-like record | Reference data. Identified by a UUIDv7. Saved and versioned, **never posted**. | Customers, products, warehouses |
| **Document** | JSON-like record | A business event. Identified by a UUIDv7 and has a business number. Saved and versioned, and it can be **posted** to registers. | Goods receipt, invoice, transfer |
| **Register** | Table | Rows of movements. Its state is always derived from those movements. | Inventory balance, prices |
| **Movement** | Table row | One row written into a register when a document is posted. It is tagged with the posting that created it. | +10 units of item X at warehouse W |
| **Movement script** | JavaScript in document metadata | Turns a document revision into movements. Runs on the backend in a sandbox. | See [Movement scripts](movement-scripts.md) |
| **Journal** | List definition | A list that covers one or more document types and shows a shared set of columns. | "All receipts" |
| **Form** | Layout metadata | An edit or list form for a catalog, document, journal or register. | Invoice edit form |

### How they relate

```
 Catalog ◄──── reference ──── Document ──── movement script ───► Movements ───► Register
 (Product,                    (GoodsReceipt)   (on post)          (rows)          (InventoryBalance)
  Warehouse)                        │
                                    └── listed by ──► Journal
 Forms render catalogs, documents, journals and registers.
```

## Identifiers and numbers

- Tenant and app names are slugs matching `^[a-z0-9][a-z0-9-]{0,62}$`.
- Catalogs, documents and postings use **UUIDv7** ids. Any node or external source can generate them. A client may supply the id on create (for imports and safe retries); if it already exists, the request fails with `already_exists`.
- Documents also get a business **number**, separate from the id: sequential per tenant, app, document type and year of the document date, formatted `{prefix}-{year}-{seq}` with a 6-digit seq (for example `GR-2026-000123`). The year is the UTC year of the document's `date`. See [Document lifecycle](document-lifecycle.md#document-numbers).

## Attribute types

Catalogs, documents and table parts are made of **attributes**. Each attribute has one of these types:

| Type | Holds |
|---|---|
| `integer` | Whole numbers |
| `number` | Decimal numbers |
| `string` | Text |
| `dateTime` | A timestamp |
| `boolean` | True or false |
| `reference` | A link to a catalog or document. It also names the **view columns** that are copied into the record for display, so a list can show the customer's name without a lookup. A stored value is `{ "type": "...", "id": "<uuid>" }` plus an optional `"space": { "tenant", "app" }` for future shared data spaces. Without `space` the reference is local. The MVP accepts local references only (`validation_error` otherwise). |
| `table` | A nested list of rows with their own attributes. This is the document's **table part**, such as invoice lines. |

Every document type also has a built-in, required top-level `date` attribute (`dateTime`, the business date). It can't be removed or renamed. The day and year of a document are computed in UTC in the MVP.

## Registers

A register is a table of movements. Each movement has:

- **Dimensions:** the key that movements are grouped by. For example, `item` and `warehouse`.
- **Facts:** numeric values that are aggregated. For example, `quantity` and `amount`.
- **Auxiliaries:** descriptive values that are stored but not aggregated.
- **A `date` and a `timestamp`:** the business date of the movement, and the time its posting committed (see [Ordering and time](posting-engine.md#ordering-and-time)).

Each register also has a **granularity**: one of `minute`, `hour`, `day`, `week`, `biweek`, `month`, `quarter`, `year` or `current`. It is chosen **per register** for its use case, for example `day` for inventory (the stock at the end of each day). In the MVP it groups `accumulator` turnovers. After the MVP it becomes the bucket size of stored totals.

### Register kinds

The kind decides how the register's value at time *T* is calculated from its movements.

| Kind | Value at time T | Typical use |
|---|---|---|
| `state` | The **latest** movement at or before T, for each set of dimension values | Prices, statuses, assignments |
| `balance` | The **sum** of facts over all movements at or before T, for each set of dimension values | Stock on hand, receivables |
| `accumulator` | The **sum** of facts **within a period**, grouped by `granularity` | Sales turnover, hours worked |

**Example.** An `InventoryBalance` register of kind `balance`, with dimensions `item` and `warehouse` and fact `quantity`:

| date | item | warehouse | quantity |
|---|---|---|---|
| Nov 1 | Bolt | Main | +100 |
| Nov 5 | Bolt | Main | −30 |
| Nov 9 | Bolt | Main | +20 |

The balance of (Bolt, Main) is 70 on Nov 6 and 90 on Nov 10.

Because the register's value is always calculated from movements, posting a document only **adds** rows and unposting only **removes** them. Nothing is updated in place.

## Catalogs and documents compared

| | Catalog | Document |
|---|---|---|
| Saved as immutable revisions | Yes | Yes |
| Has history | Yes (`saved` events only) | Yes (`saved`, `posted`, `post_failed`, `unposted`) |
| Can be posted | No | Yes |
| Has a movement script | No | Yes, in the `processor` field |

Catalogs are not period-locked (see [Document lifecycle](document-lifecycle.md#lock-date)). Whether catalogs can be locked in any other way is still open. See [Open questions](roadmap.md#open-questions).
