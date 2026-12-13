#!/usr/bin/env python3
"""Chrome native messaging bridge. Accepts only SwissTransfer download UUIDs."""
import json
import re
import struct
import subprocess
import sys
import urllib.parse

def reply(value):
    data = json.dumps(value).encode()
    sys.stdout.buffer.write(struct.pack('<I', len(data)) + data)
    sys.stdout.buffer.flush()

def normalize(value):
    if not isinstance(value, str) or len(value) > 2048:
        raise ValueError('Link non valido')
    parsed = urllib.parse.urlsplit(value)
    if (parsed.scheme != 'https' or parsed.hostname not in ('www.swisstransfer.com', 'swisstransfer.com')
            or parsed.username or parsed.password or parsed.port not in (None, 443)):
        raise ValueError('Dominio non consentito')
    match = re.fullmatch(r'/dl?/([a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12})/?', parsed.path)
    if not match:
        raise ValueError('Link SwissTransfer non valido')
    return 'https://www.swisstransfer.com/' + parsed.path.strip('/').split('/')[0] + '/' + match.group(1).lower()

def main():
    header = sys.stdin.buffer.read(4)
    if len(header) != 4:
        return
    length = struct.unpack('<I', header)[0]
    if not 0 < length <= 4096:
        reply({'ok': False, 'error': 'Messaggio non valido'})
        return
    data = sys.stdin.buffer.read(length)
    if len(data) != length:
        raise ValueError('Messaggio incompleto')
    message = json.loads(data)
    link = normalize(message.get('url'))
    scheme = 'gs-swisstransfer://download?' + urllib.parse.urlencode({'url': link})
    # Resolve the registered app by bundle ID; never interpret input as shell code.
    subprocess.run(['/usr/bin/open', '-b', 'it.giulioschiavo.swisstransfer.app', scheme], check=True, capture_output=True)
    reply({'ok': True})

if __name__ == '__main__':
    try:
        main()
    except Exception:
        reply({'ok': False, 'error': 'Impossibile aprire il link in Suisser'})
