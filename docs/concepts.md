# Core concepts

## The building blocks

| Concept | Shape | What it is | Example |
|---|---|---|---|
| **Tenant** | Installation | An organization that uses the platform. It owns its database, configuration, apps and API, separate from every other tenant. The tenant is a configuration constant, not part of keys or URLs. Shared data spaces and configuration packages between tenants are planned post-MVP. | `acme` |
| **App** | Container | One configured application of the tenant. All metadata and data are scoped to an app. Apps are isolated from each other in data and in transactions: nothing reads, writes, posts or locks across apps. | `store` |
| **Catalog** | JSON-like record | Reference data. Identified by a UUIDv7. Saved and versioned, **never posted**. | Customers, products, warehouses |
| **Document** | JSON-like record | A business event. Identified by a UUIDv7 and has a business number. Saved and versioned, and it can be **posted** to registers. | Goods receipt, invoice, transfer |
| **Register** | Table | Rows of movements. Its totals are stored, but can always be rebuilt from those movements. | Inventory balance, prices |
| **Movement** | Table row | One row written into a register when a document is posted. It names the document it came from. | +10 units of item X at warehouse W |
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

- App names are slugs matching `^[a-z0-9][a-z0-9-]{0,62}$`.
- Catalogs, documents and postings use **UUIDv7** ids. Any node or external source can generate them. A client may supply the id on create (for imports and safe retries); if it already exists, the request fails with `already_exists`.
- Documents also get a business **number**, separate from the id: sequential per document type, restarting every year, formatted `{prefix}-{year}-{seq}` with a 6-digit seq (for example `GR-2026-000123`). The year is the UTC year of the document's `date`; moving the date to another year gives the document a new number. See [Document lifecycle](document-lifecycle.md#document-numbers).

## Attribute types

Catalogs, documents and table parts are made of **attributes**. Each attribute has one of these types:

| Type | Holds |
|---|---|
| `integer` | Whole numbers |
| `number` | Decimal numbers |
| `string` | Text |
| `dateTime` | A date and time, with up to microsecond precision |
| `boolean` | True or false |
| `reference` | A link to a catalog or document. It also names the **view columns** that are copied into the record for display, so a list can show the customer's name without a lookup. A stored value is `{ "type": "...", "id": "<uuid>" }` plus an optional `"space": "<name>"` for future shared data spaces. Without `space` the reference is local. The MVP accepts local references only (`validation_error` otherwise). |
| `table` | A nested list of rows with their own attributes. This is the document's **table part**, such as invoice lines. |

Every document type also has a built-in, required top-level `date` attribute (`dateTime`, the business date and time). It can't be removed or renamed. The day and year of a document are computed in UTC in the MVP.

## Registers

A register is a table of movements. Each movement has:

- **Dimensions:** the key that movements are grouped by. For example, `item` and `warehouse`.
- **Facts:** numeric values that are aggregated. For example, `quantity` and `amount`.
- **Auxiliaries:** descriptive values that are stored but not aggregated.
- **A `timestamp`:** always the date and time of its document (see [Ordering and time](posting-engine.md#ordering-and-time)).
- **Its document:** `documentId`, plus a copy of the document's type and number, so reports don't need to load the document.

Each register also has a **granularity**: one of `minute`, `hour`, `day`, `week`, `biweek`, `month`, `quarter`, `year` or `current`. It is chosen **per register** for its use case, for example `day` or `month` for sales turnover. In the MVP it is the bucket size of stored `accumulator` totals. After the MVP it is also the bucket size of balance and state snapshots, such as the stock at the end of each day.

### Register kinds

The kind decides how the register's value at time *T* is calculated from its movements.

| Kind | Value at time T | Typical use |
|---|---|---|
| `state` | The **latest** movement at or before T, for each set of dimension values | Prices, statuses, assignments |
| `balance` | The **sum** of facts over all movements at or before T, for each set of dimension values | Stock on hand, receivables |
| `accumulator` | The **sum** of facts **within a period**, grouped by `granularity` | Sales turnover, hours worked |

**Example.** An `InventoryBalance` register of kind `balance`, with dimensions `item` and `warehouse` and fact `quantity`:

| timestamp | item | warehouse | quantity |
|---|---|---|---|
| Nov 1 | Bolt | Main | +100 |
| Nov 5 | Bolt | Main | −30 |
| Nov 9 | Bolt | Main | +20 |

The balance of (Bolt, Main) is 70 on Nov 6 and 90 on Nov 10.

Posting a document only **adds** movements and unposting only **removes** them; a movement is never updated in place. The platform also stores the current totals, so reading a balance doesn't sum the whole register. See [Stored totals](posting-engine.md#stored-totals).

## Catalogs and documents compared

| | Catalog | Document |
|---|---|---|
| Saved as immutable revisions | Yes | Yes |
| Has history | Yes (`saved` events only) | Yes (`saved`, `posted`, `post_failed`, `unposted`) |
| Can be posted | No | Yes |
| Has a movement script | No | Yes, in the `processor` field |

Catalogs are not period-locked (see [Document lifecycle](document-lifecycle.md#lock-date)). Whether catalogs can be locked in any other way is still open. See [Open questions](roadmap.md#open-questions).
