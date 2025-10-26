import random
import json
import gzip
import time
from faker import Faker
from datetime import datetime, timedelta
import argparse
import boto3

fake = Faker()

INVENTORY = {
    "T-Shirt": {
        "sizes": ["S", "M", "L", "XL"],
        "colors": ["Black", "White", "Blue", "Red"]
    },
    "Jeans": {
        "sizes": ["30", "32", "34", "36", "38"],
        "colors": ["Blue", "Black", "Grey"]
    },
    "Shoes": {
        "sizes": ["7", "8", "9", "10", "11"],
        "colors": ["White", "Black", "Brown"]
    }
}

def generate_inventory():
    products = []
    for item, attrs in INVENTORY.items():
        for size in attrs["sizes"]:
            for color in attrs["colors"]:
                sku = f"{item[:2].upper()}{size}{color[:2].upper()}{random.randint(1000,9999)}"
                price = {
                    "T-Shirt": random.uniform(15, 30),
                    "Jeans": random.uniform(40, 80),
                    "Shoes": random.uniform(50, 120)
                }[item]
                products.append({
                    "sku": sku,
                    "name": item,
                    "size": size,
                    "color": color,
                    "price": round(price, 2)
                })
    return products

def generate_stores(num_stores):
    return [
        {
            "store_id": f"STORE{i+1:03d}",
            "store_name": f"{fake.company()} {fake.city()}",
            "cashiers": [
                {
                    "cashier_id": f"EMP{j+1:04d}",
                    "cashier_name": fake.name()
                }
                for j in range(random.randint(2, 4))
            ]
        }
        for i in range(num_stores)
    ]

def generate_customer():
    loyalty = random.random() < 0.4
    return {
        "customer_id": f"LOYAL{random.randint(100000,999999)}" if loyalty else "GUEST",
        "customer_name": fake.name() if loyalty else "Guest Customer",
        "email": fake.email() if loyalty else None,
        "phone": fake.phone_number() if loyalty else None,
        "loyalty_member": loyalty
    }

def generate_transaction(stores, products, invalid=False):
    store = random.choice(stores)
    cashier = random.choice(store["cashiers"])
    customer = generate_customer()
    num_items = random.randint(1, 5)
    items = random.sample(products, num_items)
    transaction_items = []
    total = 0.0
    for item in items:
        quantity = random.randint(1, 3)
        item_total = round(item["price"] * quantity, 2)
        transaction_items.append({
            "sku": item["sku"],
            "name": item["name"],
            "size": item["size"],
            "color": item["color"],
            "unit_price": item["price"],
            "quantity": quantity,
            "total": item_total
        })
        total += item_total

    if invalid:
        total = -abs(total)  # Make total negative
    
    transaction = {
        "transaction_id": f"TXN{random.randint(10000000,99999999)}",
        "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S.%f"),
        "store_id": store["store_id"],
        "store_name": store["store_name"],
        "cashier_id": cashier["cashier_id"],
        "cashier_name": cashier["cashier_name"],
        "customer": customer,
        "num_items": len(transaction_items),
        "items": transaction_items,
        "total": round(total, 2)
    }
    return transaction

def generate_transactions(num_stores, num_transactions, invalid_percent):
    print(f"Generating {num_transactions} transactions across {num_stores} stores with {invalid_percent}% invalid transactions")
    products = generate_inventory()
    stores = generate_stores(num_stores)
    num_invalid = int(num_transactions * invalid_percent / 100)
    invalid_indices = set(random.sample(range(num_transactions), num_invalid))
    transactions = [
        generate_transaction(stores, products, invalid=(i in invalid_indices))
        for i in range(num_transactions)
    ]
    return transactions

def send_batch_to_kinesis(stream_name, batch):
    client = boto3.client('kinesis')
    records = []
    for txn in batch:
        json_bytes = json.dumps(txn).encode('utf-8')
        gzipped = gzip.compress(json_bytes)
        records.append({
            'Data': gzipped,
            'PartitionKey': txn["store_id"]
        })
    response = client.put_records(
        StreamName=stream_name,
        Records=records
    )
    return response

def main():
    parser = argparse.ArgumentParser(description="Send POS transactions to Kinesis")
    parser.add_argument("--num_stores", type=int, default=3, help="Number of store locations")
    parser.add_argument("--num_transactions", type=int, default=10, help="Number of transactions to generate")
    parser.add_argument("--stream_name", type=str, required=True, help="Kinesis Data Stream name")
    parser.add_argument("--interval", type=float, default=1.0, help="Interval in seconds between transactions")
    parser.add_argument("--invalid_percent", type=float, default=5.0, help="Percent of invalid transactions (total < 0)")
    args = parser.parse_args()

    transactions = generate_transactions(args.num_stores, args.num_transactions, args.invalid_percent)
    print(f"Generated {len(transactions)} transactions")
    idx = 0
    total = len(transactions)
    while idx < total:
        batch_size = random.randint(5, 20)
        batch = transactions[idx:idx+batch_size]
        response = send_batch_to_kinesis(args.stream_name, batch)
        print(f"Sent batch of {len(batch)} transactions to Kinesis stream {args.stream_name}")
        idx += batch_size
        time.sleep(args.interval)

if __name__ == "__main__":
    main()