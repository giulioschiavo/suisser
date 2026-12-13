import csv
import json
import os
from pathlib import Path

path = Path(os.environ.get('SUISSER_DATA_DIR', Path.home() / 'Library/Application Support/SwissTransfer/Dati')) / 'Storico Trasferimenti.csv'
try:
    with path.open(encoding='utf-8-sig', newline='') as stream:
        rows = list(csv.reader(stream, delimiter=';'))
    entries = [row for row in rows[1:] if len(row) == 5]
    entries.sort(key=lambda row: row[0], reverse=True)
    print(json.dumps(entries, ensure_ascii=False))
except FileNotFoundError:
    print('[]')
