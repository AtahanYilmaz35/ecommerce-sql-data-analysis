"""Build and validate the SQL project with Python's bundled SQLite engine."""
import argparse
import re
import sqlite3
from collections import Counter, defaultdict
from itertools import combinations
from pathlib import Path

from generate_data import generate

ROOT = Path(__file__).resolve().parent


def load_database():
    connection = sqlite3.connect(':memory:')
    connection.row_factory = sqlite3.Row
    connection.execute('PRAGMA foreign_keys = ON')
    for name in ('schema.sql', 'seed.sql', 'views.sql'):
        connection.executescript((ROOT / name).read_text(encoding='utf-8'))
    return connection


def execute_questions(connection):
    text = (ROOT / 'analysis.sql').read_text(encoding='utf-8')
    chunks = re.split(r'^-- (Q\d{2}) \| (.+)\n', text, flags=re.MULTILINE)
    results = {}
    for i in range(1, len(chunks), 3):
        qid, title, sql = chunks[i:i+3]
        cursor = connection.execute(sql)
        results[qid] = (title, [tuple(row) for row in cursor.fetchall()], [col[0] for col in cursor.description])
    assert len(results) == 13, f'Expected 13 questions; found {len(results)}'
    return results


def validate(connection, results):
    checks = connection.execute((ROOT / 'quality_checks.sql').read_text(encoding='utf-8')).fetchall()
    assert len(checks) == 11 and all(row['invalid_rows'] == 0 for row in checks), [tuple(row) for row in checks]
    assert connection.execute('PRAGMA integrity_check').fetchone()[0] == 'ok'
    assert not connection.execute('PRAGMA foreign_key_check').fetchall()

    # Rebuild the reference data in Python, independently of any SQL view.
    data = {name: rows for name, (_, rows) in generate().items()}
    for name, rows in data.items():
        assert connection.execute(f'SELECT COUNT(*) FROM {name}').fetchone()[0] == len(rows)
    ords = {r[0]: r for r in data['orders']}
    customers = {r[0]: r for r in data['customers']}
    products = {r[0]: r for r in data['products']}
    returns = {r[1]: r for r in data['item_returns']}
    days = {r[0]: r[2] for r in data['calendar_days']}
    delivered = {i: row for i, row in ords.items() if row[3] == 'Delivered'}
    buyers = {r[1] for r in delivered.values()}
    totals = Counter()
    categories = defaultdict(Counter)
    months = defaultdict(Counter)
    buyer_orders = defaultdict(list)
    buyer_sales = Counter()
    order_categories = defaultdict(set)
    by_product = defaultdict(Counter)
    delivery_groups = defaultdict(list)
    reasons = defaultdict(Counter)
    for order in delivered.values():
        buyer_orders[order[1]].append(order)
        delivery_groups[(order[5], customers[order[1]][3])].append((days[order[7]] - days[order[2]], days[order[7]] > days[order[6]]))
    for item_id, order_id, product_id, qty, price, discount, cost in data['order_items']:
        if order_id not in delivered:
            continue
        order = delivered[order_id]
        category = products[product_id][3]
        returned = returns[item_id][3] if item_id in returns else 0
        amounts = {'sold':qty,'returned':returned,'list':qty*price,'discount':qty*discount,
                   'booked':qty*(price-discount),'refund':returned*(price-discount),
                   'net':(qty-returned)*(price-discount),'profit':(qty-returned)*(price-discount-cost)}
        for target in (totals,categories[category],months[order[2][:7]],by_product[product_id]):
            target.update(amounts)
        buyer_sales[order[1]] += amounts['net']
        order_categories[order_id].add(category)
        if item_id in returns:
            reasons[returns[item_id][4]].update({'events':1,'returned':returned,'refund':amounts['refund']})

    def q(qid):
        return [dict(zip(results[qid][2], row)) for row in results[qid][1]]

    def cents(amount):
        return round(amount * 100)

    overview = q('Q01')[0]
    assert overview['delivered_orders'] == len(delivered)
    assert overview['buying_customers'] == len(buyers)
    assert overview['sold_units'] == totals['sold'] and overview['returned_units'] == totals['returned']
    for field, key in [('list_sales_try','list'),('discounts_try','discount'),('booked_sales_try','booked'),('refunds_try','refund'),('net_sales_try','net'),('gross_profit_try','profit')]:
        assert cents(overview[field]) == totals[key], (field, overview[field], totals[key])
    assert abs(overview['net_aov_try'] - totals['net'] / 100 / len(delivered)) < .011
    assert abs(overview['gross_margin_pct'] - totals['profit'] / totals['net'] * 100) < .011

    monthly = q('Q02')
    assert len(monthly) == 12 and monthly[0]['mom_growth_pct'] is None
    for row in monthly:
        assert cents(row['net_sales_try']) == months[row['month_key']]['net']
        assert cents(row['gross_profit_try']) == months[row['month_key']]['profit']
    assert sum(r['orders'] for r in monthly) == len(delivered)

    for row in q('Q03'):
        t = categories[row['category']]
        assert cents(row['net_sales_try']) == t['net'] and cents(row['gross_profit_try']) == t['profit']
        assert row['kept_units'] == t['sold'] - t['returned']
    assert sum(cents(r['net_sales_try']) for r in q('Q03')) == totals['net']

    expected_ranked = set()
    for category in categories:
        values = sorted({by_product[p[0]]['net'] for p in products.values() if p[3] == category}, reverse=True)
        for p in products.values():
            if p[3] == category and by_product[p[0]]['net'] in values[:3]:
                expected_ranked.add((category, p[2], values.index(by_product[p[0]]['net']) + 1, by_product[p[0]]['net']))
    assert {(r['category'],r['product_name'],r['category_rank'],cents(r['net_sales_try'])) for r in q('Q04')} == expected_ranked

    acquisition = defaultdict(Counter)
    cohort = defaultdict(Counter)
    first_repeat = defaultdict(Counter)
    for customer_id, orders in buyer_orders.items():
        orders.sort(key=lambda o: (o[2],o[0]))
        acquisition[customers[customer_id][2]].update({'buyers':1,'repeat':int(len(orders)>=2)})
        first = orders[0]
        if first[2] <= '2025-12-01':
            cohort[first[2][:7]].update({'eligible':1,'repeat':int(len(orders)>1 and days[orders[1][2]]-days[first[2]]<=30)})
        for idx, order in enumerate(orders):
            first_repeat[order[2][:7]].update({'first':int(idx==0),'repeat':int(idx>0)})
    for r in q('Q05'):
        v = acquisition[r['acquisition_channel']]
        assert (r['buying_customers'],r['repeat_buyers']) == (v['buyers'],v['repeat'])
    for r in q('Q06'):
        v = cohort[r['month_key']]
        assert (r['eligible_first_buyers'],r['repeated_within_30_days']) == (v['eligible'],v['repeat'])
    for r in q('Q07'):
        v = categories[r['category']]
        assert (r['sold_units'],r['returned_units'],cents(r['refunds_try'])) == (v['sold'],v['returned'],v['refund'])
    for r in q('Q08'):
        group = delivery_groups[r['carrier'],r['region']]
        assert r['delivered_orders'] == len(group) and r['late_orders'] == sum(late for _,late in group)
        assert abs(r['avg_delivery_days'] - sum(d for d,_ in group)/len(group)) < .011
    for r in q('Q09'):
        group = [o for o in ords.values() if o[4] == r['channel']]
        assert r['placed_orders'] == len(group) and r['cancelled_orders'] == sum(o[3]=='Cancelled' for o in group)

    pairs = Counter(pair for cats in order_categories.values() for pair in combinations(sorted(cats),2))
    assert {(r['category_a'],r['category_b']):r['joint_orders'] for r in q('Q10')} == dict(pairs)
    sorted_buyers = sorted(buyers,key=lambda c: (-buyer_sales[c],c))
    size, remainder = divmod(len(sorted_buyers),10)
    idx = 0
    for r in q('Q11'):
        n = size + int(r['revenue_decile'] <= remainder)
        expected = sum(buyer_sales[c] for c in sorted_buyers[idx:idx+n])
        assert r['buyers'] == n and cents(r['net_sales_try']) == expected
        idx += n
    assert idx == len(buyers)
    for r in q('Q12'):
        v = reasons[r['reason']]
        assert (r['return_events'],r['returned_units'],cents(r['refunds_try'])) == (v['events'],v['returned'],v['refund'])
    for r in q('Q13'):
        v = first_repeat[r['month_key']]
        assert (r['first_purchases'],r['repeat_purchases']) == (v['first'],v['repeat'])
    assert sum(r['first_purchases'] for r in q('Q13')) == len(buyers)
    assert sum(cents(r['net_sales_try']) for r in q('Q11')) == totals['net']

    print(f'PASS: {len(checks)} SQL data-quality checks, referential integrity, and all 13 analysis queries reconciled to independent Python calculations.')
    return checks


def format_value(value):
    if value is None:
        return 'n/a'
    if isinstance(value, float):
        return f'{value:,.2f}'
    if isinstance(value, int):
        return f'{value:,}'
    return str(value).replace('|','\\|')


def markdown_table(headers, rows):
    return '\n'.join(['| ' + ' | '.join(headers) + ' |', '| ' + ' | '.join('---' for _ in headers) + ' |'] +
        ['| ' + ' | '.join(format_value(v) for v in row) + ' |' for row in rows])


def write_results(results, checks):
    lines = ['# Query results', '', 'Generated by `python run_analysis.py --write-results`. All data is synthetic.', '']
    for qid,(title,rows,headers) in results.items():
        lines.extend([f'## {qid} — {title}', '', markdown_table(headers,rows), ''])
    lines.extend(['## Data quality checks', '', markdown_table(['check_name','invalid_rows'],checks),''])
    (ROOT / 'results.md').write_text('\n'.join(lines),encoding='utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write-results',action='store_true',help='Regenerate results.md from the SQL queries')
    parser.add_argument('--export-db',action='store_true',help='Write ecommerce.sqlite; will not overwrite an existing file')
    args = parser.parse_args()
    connection = load_database()
    results = execute_questions(connection)
    checks = validate(connection, results)
    for qid,(title,rows,_) in results.items():
        print(f'{qid} {title}: {len(rows)} result rows')
    if args.write_results:
        write_results(results, checks)
    if args.export_db:
        path = ROOT / 'ecommerce.sqlite'
        if path.exists():
            raise FileExistsError(f'{path.name} already exists; rename or remove it before exporting.')
        with sqlite3.connect(path) as target:
            connection.backup(target)
        print(f'Exported {path.name}')
    connection.close()

if __name__ == '__main__':
    main()
