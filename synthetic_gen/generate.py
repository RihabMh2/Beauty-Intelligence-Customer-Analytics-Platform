"""Deterministic synthetic retail data generator (same seed + params + input products => identical output).

Tables (Parquet): customers, stores, products_price_history -> product_price_history, promotions,
promotion_products (helper for promotion scope), orders, order_items, inventory.
Every row carries _source_system='synthetic_generator', _generator_version, _seed.
Generated customers are NEVER linked to Amazon user_id and contain no real person data (e-mail on the
reserved .invalid TLD, placeholder phone, no names).

  python -m synthetic_gen.generate --products products.parquet --out out/ --seed 42 \
      --customers 200000 --orders 2000000 --stores 50
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from dataclasses import asdict, dataclass
from datetime import date

import numpy as np
import pyarrow as pa
import pyarrow.compute as pc
import pyarrow.parquet as pq

GENERATOR_VERSION = "1.0.0"
SOURCE_SYSTEM = "synthetic_generator"
EPOCH = date(1970, 1, 1)


@dataclass(frozen=True)
class Params:
    seed: int = 42
    customers: int = 200_000
    orders: int = 2_000_000
    stores: int = 50
    catalog_size: int = 5_000
    assortment_per_store: int = 500
    promotions: int = 60
    start_date: str = "2025-01-01"
    end_date: str = "2026-12-31"
    inventory_days: int = 30


COUNTRIES = ["FR", "DE", "ES", "IT", "NL", "BE", "GB", "MA", "US"]
COUNTRY_W = np.array([.28, .18, .12, .10, .07, .06, .08, .05, .06])
CITIES = {"FR": ["Paris", "Lyon", "Lille", "Bordeaux"], "DE": ["Berlin", "Hamburg", "Munich"], "ES": ["Madrid", "Barcelona"],
          "IT": ["Milan", "Rome"], "NL": ["Amsterdam", "Utrecht"], "BE": ["Brussels", "Ghent"], "GB": ["London", "Leeds"],
          "MA": ["Casablanca", "Rabat"], "US": ["New York", "Chicago"]}
TIERS = ["none", "silver", "gold", "platinum"]


def _days(d: str) -> int:
    return (date.fromisoformat(d) - EPOCH).days


def _ids(prefix: str, ints: np.ndarray, width: int) -> pa.Array:
    s = pc.cast(pa.array(ints, pa.int64()), pa.string())
    s = pc.utf8_lpad(s, width, "0")
    return pc.binary_join_element_wise(pa.scalar(prefix), s, "")


def _prov(n: int, seed: int) -> dict:
    return {
        "_source_system": pa.array([SOURCE_SYSTEM] * n, pa.string()),
        "_generator_version": pa.array([GENERATOR_VERSION] * n, pa.string()),
        "_seed": pa.array(np.full(n, seed, np.int64)),
    }


def _date32(days: np.ndarray) -> pa.Array:
    return pa.array(days.astype(np.int32), pa.date32())


def _ts(days: np.ndarray, secs: np.ndarray | int = 0) -> pa.Array:
    micros = (days.astype(np.int64) * 86400 + secs) * 1_000_000
    return pa.array(micros, pa.timestamp("us", tz="UTC"))


def _table(cols: dict) -> pa.Table:
    return pa.table(cols)


def generate(products: pa.Table, p: Params) -> dict[str, pa.Table]:
    ss = np.random.SeedSequence(p.seed)
    r_prod, r_store, r_cust, r_promo, r_order, r_inv = (np.random.Generator(np.random.PCG64(s)) for s in ss.spawn(6))
    d0, d1 = _days(p.start_date), _days(p.end_date)
    ndays = d1 - d0 + 1

    # ---------------- catalogue (subset of Amazon silver items) ----------------
    prod = products.filter(pc.is_valid(products["parent_asin"]))
    prod = prod.select(["parent_asin", "rating_number", "price"])
    prod = prod.set_column(1, "rating_number", pc.fill_null(pc.cast(prod["rating_number"], pa.int64()), 0))
    prod = prod.take(pc.sort_indices(prod, sort_keys=[("rating_number", "descending"), ("parent_asin", "ascending")]))
    prod = prod.slice(0, p.catalog_size)
    nprod = prod.num_rows
    pop = np.log1p(np.nan_to_num(pc.cast(prod["rating_number"], pa.float64()).to_numpy(zero_copy_only=False).astype(float))) + 1.0
    base = pc.cast(prod["price"], pa.float64()).to_numpy(zero_copy_only=False).astype(float)
    gen_price = np.round(r_prod.lognormal(np.log(14.0), 0.6, nprod), 2)
    price0 = np.where(np.isfinite(base) & (base > 0), np.round(base, 2), np.clip(gen_price, 1.5, 250))
    n_chg = r_prod.choice([0, 1, 2, 3], nprod, p=[.45, .30, .15, .10])
    ph_prod = [np.arange(nprod)]; ph_day = [np.full(nprod, d0)]; ph_price = [price0]
    cur = price0.copy()
    for k in (1, 2, 3):
        sel = np.where(n_chg >= k)[0]
        cur = cur.copy()
        cur[sel] = np.round(cur[sel] * r_prod.uniform(0.85, 1.15, len(sel)), 2).clip(min=0.99)
        ph_prod.append(sel); ph_day.append(r_prod.integers(d0 + 30 * k, d1 + 1, len(sel))); ph_price.append(cur[sel])
    hp = np.concatenate(ph_prod); hd = np.concatenate(ph_day); hpr = np.concatenate(ph_price)
    order = np.lexsort((hd, hp))  # product, then day
    hp, hd, hpr = hp[order], hd[order], hpr[order]
    hkey = hp.astype(np.int64) * 100_000 + (hd - d0)
    asin = pa.array(prod["parent_asin"].to_numpy(), pa.string())
    price_history = _table({
        "parent_asin": pc.take(asin, pa.array(hp)), "valid_from": _date32(hd),
        "price": pa.array(hpr, pa.float64()), "currency": pa.array(["EUR"] * len(hp), pa.string()),
        **_prov(len(hp), p.seed)})

    # ---------------- stores ----------------
    ns = p.stores
    s_country = r_store.choice(len(COUNTRIES), ns, p=COUNTRY_W / COUNTRY_W.sum())
    s_city = [CITIES[COUNTRIES[c]][int(r_store.integers(len(CITIES[COUNTRIES[c]])))] for c in s_country]
    s_type = np.where(np.arange(ns) == 0, "online", r_store.choice(["mall", "high_street", "outlet"], ns, p=[.5, .35, .15]))
    s_open = r_store.integers(d0 - 2000, d0 - 30, ns)
    stores = _table({
        "store_id": _ids("S", np.arange(ns), 4), "store_name": pa.array([f"Store {i:04d}" for i in range(ns)]),
        "country_code": pa.array([COUNTRIES[c] for c in s_country]), "city": pa.array(s_city),
        "store_type": pa.array(s_type.tolist()), "opened_date": _date32(s_open),
        "updated_at": _ts(np.full(ns, d0)), **_prov(ns, p.seed)})
    a = min(p.assortment_per_store, nprod)
    assort = np.empty((ns, a), np.int64)
    for s in range(ns):
        pick = r_store.choice(nprod, a, replace=False, p=pop / pop.sum())
        assort[s] = pick[np.argsort(-pop[pick], kind="stable")]

    # ---------------- customers ----------------
    nc = p.customers
    c_country = r_cust.choice(len(COUNTRIES), nc, p=COUNTRY_W / COUNTRY_W.sum())
    c_signup = r_cust.integers(d0 - 730, d1 - 30, nc)
    c_home = r_cust.integers(1, ns, nc) if ns > 1 else np.zeros(nc, np.int64)
    c_tier = r_cust.choice(len(TIERS), nc, p=[.6, .25, .11, .04])
    cid = np.arange(1, nc + 1)
    emails = pc.binary_join_element_wise(pa.scalar("customer_"), pc.cast(pa.array(cid), pa.string()), pa.scalar("@example.invalid"), "")
    phones = pc.binary_join_element_wise(pa.scalar("+000"), pc.utf8_lpad(pc.cast(pa.array(cid), pa.string()), 9, "0"), "")
    customers = _table({
        "customer_id": _ids("C", cid, 8), "email": emails, "phone": phones,
        "country_code": pa.array([COUNTRIES[c] for c in c_country]),
        "birth_year": pa.array(r_cust.integers(1950, 2007, nc).astype(np.int32)),
        "signup_date": _date32(c_signup), "loyalty_tier": pa.array([TIERS[t] for t in c_tier]),
        "marketing_opt_in": pa.array(r_cust.random(nc) < 0.55), "home_store_id": _ids("S", c_home, 4),
        "updated_at": _ts(np.full(nc, d0)), **_prov(nc, p.seed)})

    # ---------------- promotions ----------------
    npro = p.promotions
    pr_start = r_promo.integers(d0, d1 - 7, npro)
    pr_end = np.minimum(pr_start + r_promo.integers(7, 29, npro), d1)
    pr_pct = r_promo.choice([5, 10, 15, 20, 25, 30], npro)
    promotions = _table({
        "promotion_id": _ids("P", np.arange(1, npro + 1), 4),
        "promotion_name": pa.array([f"Promo {i:04d} -{int(pc_)}%" for i, pc_ in zip(range(1, npro + 1), pr_pct)]),
        "promotion_type": pa.array(["percent_off"] * npro), "discount_pct": pa.array(pr_pct.astype(np.int32)),
        "start_date": _date32(pr_start), "end_date": _date32(pr_end),
        "updated_at": _ts(np.full(npro, d0)), **_prov(npro, p.seed)})
    member = np.zeros((npro, nprod), bool)
    pp_pro, pp_prod = [], []
    for i in range(npro):
        k = int(r_promo.integers(30, 61))
        sel = np.sort(r_promo.choice(nprod, min(k, nprod), replace=False, p=pop / pop.sum()))
        member[i, sel] = True
        pp_pro.append(np.full(len(sel), i + 1)); pp_prod.append(sel)
    pp_pro = np.concatenate(pp_pro); pp_prod = np.concatenate(pp_prod)
    promotion_products = _table({
        "promotion_id": _ids("P", pp_pro, 4), "parent_asin": pc.take(asin, pa.array(pp_prod)),
        **_prov(len(pp_pro), p.seed)})

    # ---------------- orders / order_items ----------------
    no = p.orders
    act = r_order.gamma(0.8, 1.0, nc); cum = np.cumsum(act / act.sum())
    o_cust = np.minimum(np.searchsorted(cum, r_order.random(no)), nc - 1)
    dw = 1.0 + 0.6 * (((np.arange(ndays) + d0 - _days(f"{p.start_date[:4]}-01-01")) % 365) > 300)  # Q4 uplift
    dcum = np.cumsum(dw / dw.sum())
    o_day = d0 + np.minimum(np.searchsorted(dcum, r_order.random(no)), ndays - 1)
    o_day = np.maximum(o_day, c_signup[o_cust]).clip(max=d1)
    o_sec = r_order.integers(9 * 3600, 21 * 3600, no)
    u = r_order.random(no)
    o_store = np.where(u < .30, 0, np.where(u < .30 + .45, c_home[o_cust], r_order.integers(0, ns, no)))
    o_status = r_order.choice(["completed", "cancelled", "returned"], no, p=[.93, .04, .03])
    n_lines = np.minimum(1 + r_order.poisson(1.2, no), 8)
    tot = int(n_lines.sum())
    l_order = np.repeat(np.arange(no), n_lines)
    start = np.cumsum(n_lines) - n_lines
    l_no = np.arange(tot) - np.repeat(start, n_lines) + 1
    l_store = o_store[l_order]; l_day = o_day[l_order]
    l_prod = assort[l_store, np.minimum((r_order.random(tot) ** 2 * a).astype(np.int64), a - 1)]
    l_qty = np.minimum(1 + r_order.poisson(0.3, tot), 5)
    pos = np.searchsorted(hkey, l_prod.astype(np.int64) * 100_000 + (l_day - d0), side="right") - 1
    l_price = hpr[pos]
    l_pct = np.zeros(tot)
    for i in range(npro):
        m = (l_day >= pr_start[i]) & (l_day <= pr_end[i])
        m &= member[i, l_prod]
        l_pct[m] = np.maximum(l_pct[m], pr_pct[i])
    gross = np.round(l_price * l_qty, 2)
    disc = np.round(gross * l_pct / 100.0, 2)
    net = np.round(gross - disc, 2)
    o_total = np.round(np.bincount(l_order, weights=net, minlength=no), 2)
    channel = np.where(o_store == 0, "online", "store")
    orders = _table({
        "order_id": _ids("O", np.arange(1, no + 1), 10), "customer_id": pc.take(customers["customer_id"], pa.array(o_cust)),
        "store_id": pc.take(stores["store_id"], pa.array(o_store)), "order_ts": _ts(o_day, o_sec),
        "channel": pa.array(channel.tolist()), "order_status": pa.array(o_status.tolist()),
        "order_total": pa.array(o_total), "currency": pa.array(["EUR"] * no), **_prov(no, p.seed)})
    order_items = _table({
        "order_id": _ids("O", l_order + 1, 10), "line_no": pa.array(l_no.astype(np.int32)),
        "parent_asin": pc.take(asin, pa.array(l_prod)), "quantity": pa.array(l_qty.astype(np.int32)),
        "unit_price": pa.array(l_price), "discount_amount": pa.array(disc), "net_amount": pa.array(net),
        "discount_pct": pa.array(l_pct.astype(np.int32)), **_prov(tot, p.seed)})

    # ---------------- inventory (last N days x store assortment) ----------------
    nd = min(p.inventory_days, ndays)
    inv_days = np.arange(d1 - nd + 1, d1 + 1)
    n_inv = ns * a * nd
    i_store = np.repeat(np.arange(ns), a * nd)
    i_prod = np.broadcast_to(assort[:, :, None], (ns, a, nd)).reshape(-1)
    i_day = np.broadcast_to(inv_days[None, None, :], (ns, a, nd)).reshape(-1)
    lam = np.clip(pop[i_prod] * 3, 1, 60)
    on_hand = r_inv.poisson(lam).astype(np.int32)
    on_hand[r_inv.random(n_inv) < 0.04] = 0
    on_order = np.where(on_hand < lam * 0.5, r_inv.poisson(lam, n_inv), 0).astype(np.int32)
    inventory = _table({
        "snapshot_date": _date32(i_day), "store_id": pc.take(stores["store_id"], pa.array(i_store)),
        "parent_asin": pc.take(asin, pa.array(i_prod)), "on_hand_qty": pa.array(on_hand),
        "on_order_qty": pa.array(on_order), "is_stockout": pa.array(on_hand == 0), **_prov(n_inv, p.seed)})

    return {"customers": customers, "stores": stores, "orders": orders, "order_items": order_items,
            "inventory": inventory, "promotions": promotions, "promotion_products": promotion_products,
            "product_price_history": price_history}


def write(tables: dict[str, pa.Table], out: str, p: Params) -> dict:
    os.makedirs(out, exist_ok=True)
    manifest = {"generator_version": GENERATOR_VERSION, "params": asdict(p), "tables": {}}
    for name, t in sorted(tables.items()):
        path = os.path.join(out, f"{name}.parquet")
        pq.write_table(t, path, compression="zstd", row_group_size=1_000_000)
        h = hashlib.sha256()
        with open(path, "rb") as f:
            while b := f.read(1 << 20):
                h.update(b)
        manifest["tables"][name] = {"rows": t.num_rows, "sha256": h.hexdigest()}
    with open(os.path.join(out, "_manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2, sort_keys=True)  # no wall-clock values: output is reproducible
    return manifest


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--products", required=True, help="Parquet/CSV with parent_asin, rating_number, price (from silver amazon items)")
    ap.add_argument("--out", required=True)
    d = Params()
    for k, v in asdict(d).items():
        ap.add_argument(f"--{k.replace('_', '-')}", type=type(v), default=v)
    a = ap.parse_args(argv)
    p = Params(**{k: getattr(a, k) for k in asdict(d)})
    prods = pq.read_table(a.products) if a.products.endswith(".parquet") else __import__("pyarrow.csv").csv.read_csv(a.products)
    m = write(generate(prods, p), a.out, p)
    print(json.dumps({k: v["rows"] for k, v in m["tables"].items()}))


if __name__ == "__main__":
    main()
