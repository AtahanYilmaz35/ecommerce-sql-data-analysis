"""Generate the reproducible, fictional data as portable INSERT statements."""
from datetime import date, timedelta
from pathlib import Path
from random import Random

SEED = 20251225
START = date(2024, 7, 1)
SALES_START = date(2025, 1, 1)
SALES_END = date(2025, 12, 31)
SNAPSHOT = date(2026, 2, 15)
REGIONS = ['Marmara', 'Aegean', 'Central Anatolia', 'Mediterranean', 'Black Sea']
PRODUCTS = {
    'Accessories': [('USB-C Hub', 1050, 670), ('Wireless Mouse', 460, 275), ('Keyboard', 870, 530), ('Braided Cable', 165, 68), ('Laptop Stand', 540, 315), ('Power Bank', 780, 515)],
    'Home Office': [('Desk Lamp', 680, 395), ('Desk Mat', 350, 160), ('Monitor Riser', 960, 540), ('Cable Organizer', 140, 55), ('Notebook Set', 220, 95), ('Task Timer', 290, 145)],
    'Travel': [('Packing Cubes', 480, 250), ('Travel Pillow', 320, 150), ('Daypack', 1250, 760), ('Water Bottle', 360, 170), ('Luggage Scale', 280, 135), ('Passport Holder', 210, 96)],
    'Lifestyle': [('Coffee Tumbler', 420, 215), ('Ceramic Mug', 270, 135), ('Canvas Tote', 230, 98), ('Reading Light', 310, 145), ('Scented Candle', 390, 190), ('Weekly Planner', 185, 80)],
    'Home Storage': [('Drawer Dividers', 390, 205), ('Storage Basket', 410, 220), ('Shelf Bins', 570, 330), ('Closet Hooks', 180, 85), ('Label Set', 120, 49), ('Foldable Crate', 520, 295)],
}

def generate():
    rng = Random(SEED)
    tables = {}
    calendar = []
    for i in range((SNAPSHOT - START).days + 1):
        day = START + timedelta(days=i)
        calendar.append((day.isoformat(), day.strftime('%Y-%m'), i, (day.year - 2024) * 12 + day.month))
    tables['calendar_days'] = (['calendar_date','month_key','day_index','month_index'], calendar)
    customers = []
    for i in range(1, 701):
        reg = START + timedelta(days=rng.randrange((SALES_END - START).days + 1))
        channel = rng.choices(['Organic','Paid search','Social','Referral'], [38,27,24,11])[0]
        region = rng.choices(REGIONS,[42,20,18,12,8])[0]
        customers.append((i, reg.isoformat(), channel, region))
    tables['customers'] = (['customer_id','registered_date','acquisition_channel','region'],customers)
    products = []
    for category, entries in PRODUCTS.items():
        for name, price, cost in entries:
            i = len(products) + 1
            products.append((i, f'SKU-{i:03d}', name, category, price * 100, cost * 100))
    tables['products'] = (['product_id','sku','product_name','category','list_price_cents','standard_cost_cents'],products)

    # More traffic around November, plus a smaller summer reduction.
    days = [SALES_START + timedelta(days=i) for i in range(365)]
    weights = [1.50 if d.month == 11 else 1.20 if d.month == 12 else .85 if d.month in (7,8) else 1.0 for d in days]
    order_dates = sorted(rng.choices(days, weights, k=4200))
    # Stable customer preference weights make repeat purchasing possible.
    customer_weights = {c[0]: rng.choice([1,1,1,2,3,5,8]) for c in customers}
    product_weights = {p[0]: rng.randint(3,12) for p in products}
    orders, items, item_returns = [], [], []
    for order_id, day in enumerate(order_dates, 1):
        eligible = [c for c in customers if c[1] <= day.isoformat()]
        cust = rng.choices(eligible, [customer_weights[c[0]] for c in eligible])[0]
        status = 'Cancelled' if rng.random() < (.08 if day.month == 11 else .055) else 'Delivered'
        channel = rng.choices(['Web','Mobile'], [44,56])[0]
        carrier = rng.choices(['Standard','Express','Economy'], [58,22,20])[0]
        base_days = {'Standard':4,'Express':2,'Economy':6}[carrier] + (1 if cust[3] == 'Black Sea' else 0)
        promised = day + timedelta(days=base_days)
        delay = rng.choices([-2,-1,0,1,2,3], [13,25,40,14,6,2] if carrier != 'Economy' else [8,17,32,24,13,6])[0]
        if day.month == 11 and rng.random() < .23:
            delay += 2
        delivered = day + timedelta(days=max(1, base_days + delay)) if status == 'Delivered' else None
        orders.append((order_id,cust[0],day.isoformat(),status,channel,carrier,promised.isoformat(),delivered.isoformat() if delivered else None))
        pool = products.copy()
        for _ in range(rng.choices([1,2,3,4],[48,34,15,3])[0]):
            p = rng.choices(pool, [product_weights[x[0]] for x in pool])[0]
            pool.remove(p)
            qty = rng.choices([1,2,3],[85,12,3])[0]
            discount_rate = rng.choices([0,5,10,15,20],[58,14,17,8,3] if day.month != 11 else [27,12,25,26,10])[0]
            discount = p[4] * discount_rate // 100
            item_id = len(items) + 1
            items.append((item_id,order_id,p[0],qty,p[4],discount,p[5]))
            # Keep returns attributable to original order lines. Partial returns exist.
            rate = {'Accessories':.095,'Home Office':.065,'Travel':.08,'Lifestyle':.035,'Home Storage':.055}[p[3]]
            if delivered and rng.random() < rate:
                returned_qty = rng.randint(1,qty)
                ret_date = delivered + timedelta(days=rng.randint(1,28))
                if ret_date <= SNAPSHOT:
                    reason = rng.choices(['Changed mind','Damaged','Not as described','Wrong item'], [47,20,25,8])[0]
                    item_returns.append((len(item_returns)+1,item_id,ret_date.isoformat(),returned_qty,reason))
    tables['orders'] = (['order_id','customer_id','order_date','status','channel','carrier','promised_date','delivered_date'],orders)
    tables['order_items'] = (['order_item_id','order_id','product_id','quantity','unit_price_cents','unit_discount_cents','unit_cost_cents'],items)
    tables['item_returns'] = (['return_id','order_item_id','returned_date','returned_quantity','reason'],item_returns)
    return tables

def literal(value):
    if value is None:
        return 'NULL'
    if isinstance(value,int):
        return str(value)
    return "'" + value.replace("'", "''") + "'"

def main():
    path = Path(__file__).with_name('seed.sql')
    with path.open('w',encoding='utf-8',newline='\n') as out:
        out.write('-- Synthetic data only. Generated by generate_data.py. Seed: 20251225.\n')
        out.write('-- Multi-row INSERT batches of 250 stay below SQL Server\'s 1,000-row limit.\n\n')
        for table, (columns, data) in generate().items():
            for start in range(0,len(data),250):
                out.write(f"INSERT INTO {table} ({', '.join(columns)}) VALUES\n")
                out.write(',\n'.join('(' + ', '.join(literal(v) for v in row) + ')' for row in data[start:start+250]))
                out.write(';\n\n')
            print(f'{table}: {len(data):,} rows')
    print(f'Created {path.name}')

if __name__ == '__main__':
    main()
