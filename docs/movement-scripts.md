# Movement scripts

A movement script turns a document revision into register movements. It runs every time the document is posted.

- Stored in the document type's metadata, in the `processor` field.
- Written in **JavaScript**, edited in the configurator's script editor (Monaco).
- Executed on the **backend** with [goja](https://github.com/dop251/goja), an embedded JS engine for Go. Scripts never run in the frontend.

## Contract

A script defines a function `post(doc, ctx)` that returns an array of movements.

```js
// doc: the document revision content, with references already resolved.
// ctx: read-only helpers.
function post(doc, ctx) {
  const rows = doc.lines.map((l, i) => ({
    register: "InventoryBalance",
    dimensions: { item: l.item, warehouse: doc.warehouse },
    facts: { quantity: l.quantity, amount: l.amount },
    line: i + 1,
  }));
  for (const r of rows) {
    const bal = ctx.balance("InventoryBalance", r.dimensions, doc.date);
    if (bal.quantity + r.facts.quantity < 0) ctx.fail(`Insufficient stock for ${r.dimensions.item}`);
  }
  return rows;
}
```

### Input: `doc`

The `content` of the revision being posted, with `reference` attributes already resolved. Table parts such as `doc.lines` are arrays.

### Output: movements

Each returned object describes one register row:

| Field | Meaning |
|---|---|
| `register` | The register name |
| `dimensions` | Values for every dimension of the register |
| `facts` | Numeric values for the register's facts |
| `line` | The line number, used as the last ordering key |

Every movement carries a `date` (the business date) and a `timestamp`. `date` defaults to the document's fixed `date` attribute, and a script may override it per movement. `timestamp` is the `at` of the posting's commit; scripts don't set it. Each row may also carry auxiliaries. The exact field names for the date override and auxiliaries are not fixed in the design yet.

Every row is validated against the register metadata (dimensions, facts, types) before anything is written. A mismatch fails the post with a `validation_error`.

## The `ctx` helpers

| Helper | Purpose |
|---|---|
| `ctx.balance(register, dimensions, at)` | Balance at a time. Sees **committed** movements only. |
| `ctx.state(...)` | State-register value. Committed movements only. |
| `ctx.turnover(...)` | Accumulator turnover. Committed movements only. |
| `ctx.catalog(type, id)` | Read a catalog record |
| `ctx.fail(reason)` | Stop the posting. `reason` is shown to the user in the document history. |

Only the `ctx.balance` signature appears in the design's example; the exact arguments of `ctx.state` and `ctx.turnover` are still to be defined.

Because each app has a single [posting lock](posting-engine.md#locking-and-concurrency), what `ctx.balance` returns can't change before this posting commits. So checks such as "stock must not go negative" are reliable.

## Sandbox

Scripts run with:

- **No** file, network or environment access.
- A **time limit** and a **memory limit**.
- **No wall clock and no randomness.** The same revision always produces the same movements.

Determinism lets the dry run show what a real post would produce, and makes failures reproducible.

## Errors

Each of these becomes the `reason` in the `post_failed` revision:

| Cause | API error code |
|---|---|
| Uncaught exception or syntax error in the script | `script_error` |
| `ctx.fail(reason)` | `post_failed` |
| A movement doesn't match the register metadata | `validation_error` |
| The time or memory limit is exceeded | Not specified yet (probably `script_error`) |

The document stays unposted, and nothing is written to registers.

## Dry run

The configurator's **dry run** runs the script on a saved document and shows the movements it *would* produce, without writing anything. You can also call it from the API:

```
POST /v2/tenants/{tenant}/apps/{app}/documents/{type}/{id}/dry-run
```

## Tips

- Keep scripts pure: compute from `doc` and `ctx`, then return rows.
- Set `line` so that movements in the same document and date keep a stable order.
- Write failure messages that the end user can act on, such as which item and which warehouse. They appear in the history.
- You don't need to handle reposting. A posted document is read-only, and correcting it means unpost, edit, then post.
