"""SwissTransfer web upload adapter, using its ordinary CSRF and ALTCHA flow.

No mobile attestation is fabricated. Swissfer's confirmed email cache is reused.
Only the explicit file passed by the Finder action is uploaded.
"""
import base64
import hashlib
import html
import http.cookiejar
import json
import mimetypes
import os
from pathlib import Path
import re
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import concurrent.futures
import threading

BASE = 'https://www.swisstransfer.com'
API = BASE + '/api/1'
CHUNK = 50 * 1024 * 1024

def valid_storage_url(value):
    parsed = urllib.parse.urlsplit(value)
    host = parsed.hostname or ''
    return (parsed.scheme == 'https' and not parsed.username and not parsed.password
            and parsed.port in (None, 443)
            and any(host == domain or host.endswith('.' + domain)
                    for domain in ('swisstransfer.com', 'infomaniak.com', 'infomaniakusercontent.com', 'infomaniak.ch', 'infomaniak.cloud')))

class StorageRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, new_url):
        if not valid_storage_url(new_url):
            raise RuntimeError('Reindirizzamento del server di trasferimento non consentito.')
        return super().redirect_request(request, response, code, message, headers, new_url)

def storage_open(request, timeout=120):
    url = request if isinstance(request, str) else request.full_url
    if not valid_storage_url(url):
        raise RuntimeError('Server di trasferimento non consentito.')
    return urllib.request.build_opener(StorageRedirectHandler()).open(request, timeout=timeout)

def valid_id(value):
    try:
        return str(uuid.UUID(str(value)))
    except (ValueError, TypeError, AttributeError):
        raise RuntimeError('SwissTransfer ha restituito un identificativo non valido.')

def valid_link(value):
    return isinstance(value, str) and re.fullmatch(
        r'https://(?:www\.)?swisstransfer\.com/dl?/[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}/?', value) is not None

class Client:
    def __init__(self, prompt, progress, byte_progress=None):
        self.prompt, self.progress = prompt, progress
        self.byte_progress = byte_progress or (lambda sent, total: None)
        self.jar = http.cookiejar.CookieJar()
        self.http = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self.jar))
        self.cache = Path.home() / '.config/swissfer/email-validations.json'
        self.version = ''

    def request(self, route, method='GET', body=None, inertia=False):
        url = BASE + route
        headers = {'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest',
                   'Origin': BASE, 'Referer': BASE + '/it', 'User-Agent': 'SwissTransfer-Finder/1.1'}
        if method != 'GET':
            headers['Content-Type'] = 'application/json'
            for cookie in self.jar:
                if cookie.name == 'SWISSTRANSFER-API-XSRF-TOKEN':
                    headers['X-XSRF-TOKEN'] = urllib.parse.unquote(cookie.value)
        if inertia:
            headers['X-Inertia'] = 'true'
            if self.version:
                headers['X-Inertia-Version'] = self.version
        data = json.dumps(body).encode() if body is not None else (b'' if method == 'POST' else None)
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            response = self.http.open(request, timeout=120)
        except urllib.error.HTTPError as exc:
            # Do not include server HTML, signed URLs, or session material in errors.
            raise RuntimeError('SwissTransfer ha rifiutato la richiesta (HTTP %s).' % exc.code) from None
        raw = response.read().decode('utf-8')
        try:
            result = json.loads(raw)
        except json.JSONDecodeError:
            page = re.search(r'<script data-page="app" type="application/json">(.*?)</script>', raw, re.S)
            if not page:
                page = re.search(r'data-page="(&quot;.*?)"', raw, re.S)
            if not page:
                raise RuntimeError('Risposta SwissTransfer inattesa. Il servizio potrebbe essere cambiato.')
            result = json.loads(html.unescape(page.group(1)))
        if not isinstance(result, dict):
            raise RuntimeError('Risposta SwissTransfer non valida.')
        if result.get('result') == 'error':
            error = result.get('error', {})
            raise RuntimeError('SwissTransfer: ' + str(error.get('code', 'errore')) + ': ' + str(error.get('description', 'richiesta rifiutata')))
        return result

    def save_cache(self, cache):
        self.cache.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.cache.with_name('email-validations.%s.tmp' % os.getpid())
        fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, 'w') as stream:
            json.dump(cache, stream)
        os.replace(temporary, self.cache)

    def validation(self, email, fresh=False):
        try:
            cache = json.loads(self.cache.read_text())
        except (OSError, ValueError):
            cache = {}
        validations = cache.setdefault('validations', {})
        entry = validations.get(email, {}) if not fresh else {}
        if entry.get('validated'):
            return valid_id(entry.get('id'))
        identifier = entry.get('id')
        if not identifier:
            identifier = self.request('/api/1/email-validations', 'POST', {'email': email})['data']['id']
            identifier = valid_id(identifier)
            validations[email] = {'id': identifier, 'validated': False}
            self.save_cache(cache)
        for attempt in range(3):
            code = self.prompt('Inserisci il codice di 6 caratteri inviato da SwissTransfer a ' + email + '. Controlla anche lo spam.', True)
            if not re.fullmatch(r'[A-Za-z0-9]{6}', code):
                continue
            try:
                self.request('/api/1/email-validations/' + valid_id(identifier) + '/confirm', 'POST', {'token': code})
            except RuntimeError as exc:
                if 'invalid_validation_token' in str(exc) and attempt < 2:
                    continue
                raise
            validations[email] = {'id': identifier, 'validated': True}
            cache['last_email'] = email
            self.save_cache(cache)
            return identifier
        raise RuntimeError('Verifica email non completata.')

    def proof(self):
        challenge = self.request('/api/1/altcha-challenge')
        if challenge.get('algorithm') != 'SHA-256':
            raise RuntimeError('SwissTransfer richiede una nuova versione della verifica Altcha.')
        maximum = int(challenge['maxNumber'])
        if not 0 <= maximum <= 5_000_000:
            raise RuntimeError('Verifica Altcha oltre il limite di calcolo previsto.')
        start = time.monotonic()
        for number in range(maximum + 1):
            if hashlib.sha256((challenge['salt'] + str(number)).encode()).hexdigest() == challenge['challenge']:
                solution = {key: challenge[key] for key in ('algorithm', 'challenge', 'salt', 'signature')}
                solution.update(number=number, took=int((time.monotonic() - start) * 1000))
                return base64.b64encode(json.dumps(solution).encode()).decode()
        raise RuntimeError('Verifica Altcha non completata.')

    def upload_parts(self, path, route, size):
        """At most three storage requests; session/presigning stays on one thread."""
        count = max(1, (size + CHUNK - 1) // CHUNK)
        concurrency = min(3, count)
        self.progress('Invio in parallelo: fino a %s parti simultanee' % concurrency if concurrency > 1 else 'Invio del file…')
        sent = [0] * count
        lock = threading.Lock()
        stop = threading.Event()
        etags = {}
        baseline = path.stat()

        def send_part(index, signed):
            expected = min(CHUNK, max(0, size - index * CHUNK))
            def blocks():
                remaining = expected
                with path.open('rb') as stream:
                    stream.seek(index * CHUNK)
                    while remaining:
                        if stop.is_set():
                            raise RuntimeError('Invio interrotto.')
                        block = stream.read(min(65536, remaining))
                        if not block:
                            raise RuntimeError('Il file è cambiato durante l’invio.')
                        yield block
                        remaining -= len(block)
                        with lock:
                            sent[index] += len(block)
                            self.byte_progress(sum(sent), size)
            request = urllib.request.Request(signed, data=blocks(), method='PUT',
                headers={'Content-Type': 'application/octet-stream', 'Content-Length': str(expected)})
            try:
                # This client carries no cookies or sender/session headers.
                with storage_open(request, timeout=120) as response:
                    etag = response.headers.get('ETag', '').strip()
            except (urllib.error.URLError, TimeoutError):
                raise RuntimeError('Caricamento interrotto. Nessun successo è stato registrato.') from None
            if not etag or sent[index] != expected:
                raise RuntimeError('Il server non ha confermato la ricezione completa della parte.')
            if not etag.startswith('"'):
                etag = '"' + etag.strip('"') + '"'
            return {'chunk_index': index + 1, 'etag': etag}

        executor = concurrent.futures.ThreadPoolExecutor(max_workers=concurrency)
        pending = {}
        next_index = 0
        try:
            while next_index < count or pending:
                while next_index < count and len(pending) < concurrency:
                    # Cookie jar and API session are never used concurrently.
                    part_route = route if count == 1 else route + '/chunks/' + str(next_index + 1)
                    signed = self.request(part_route, 'POST')['data']['url']
                    parsed = urllib.parse.urlsplit(signed)
                    if not valid_storage_url(signed):
                        raise RuntimeError('Indirizzo di caricamento non sicuro.')
                    pending[executor.submit(send_part, next_index, signed)] = next_index
                    next_index += 1
                done, _ = concurrent.futures.wait(pending, return_when=concurrent.futures.FIRST_COMPLETED)
                for future in done:
                    index = pending.pop(future)
                    etags[index] = future.result()
            after = path.stat()
            if (after.st_size, after.st_mtime_ns) != (baseline.st_size, baseline.st_mtime_ns) or after.st_size != size:
                raise RuntimeError('Il file è cambiato durante l’invio.')
            return [etags[index] for index in range(count)]
        finally:
            stop.set()
            for future in pending:
                future.cancel()
            executor.shutdown(wait=True, cancel_futures=True)

    def upload(self, path, email):
        path = Path(path)
        home = self.request('/it')
        self.version = home.get('version', '')
        validation = self.validation(email)
        size = path.stat().st_size
        body = dict(method='link', title='', recipients=[], email=email, message='', password='',
                    language='it', max_download=250, expires_in_days=15,
                    files=[dict(path=path.name, size=size, mime_type=mimetypes.guess_type(path.name)[0])],
                    email_validation_id=validation)
        for attempt in range(2):
            self.progress('Verifica di invio in corso…')
            body['altcha'] = self.proof()
            page = self.request('/it', 'POST', body, inertia=True)
            props = page.get('props', {})
            errors = props.get('errors', {})
            if errors:
                if attempt == 0 and ('email_validation_id' in errors or 'email' in errors):
                    body['email_validation_id'] = self.validation(email, fresh=True)
                    continue
                raise RuntimeError('Invio rifiutato: ' + json.dumps(errors, ensure_ascii=False))
            break
        transfer = props.get('transfer') or {}
        if props.get('step') != 'uploading' or len(transfer.get('files', [])) != 1:
            raise RuntimeError('SwissTransfer non ha confermato la preparazione del file.')
        remote = transfer['files'][0]
        if remote.get('path') != path.name or remote.get('size') != size:
            raise RuntimeError('Il file confermato da SwissTransfer non corrisponde alla selezione.')
        identifier, file_id = valid_id(transfer.get('id')), valid_id(remote.get('id'))
        expires = transfer.get('expires_at')
        if not isinstance(expires, (int, float)) or not time.time() < expires <= time.time() + 16 * 86400:
            raise RuntimeError('SwissTransfer non ha confermato una scadenza compatibile con i 15 giorni richiesti.')
        file_route = '/api/1/transfers/' + identifier + '/files/' + file_id
        count = max(1, (size + CHUNK - 1) // CHUNK)
        etags = self.upload_parts(path, file_route, size)
        self.request(file_route, 'PATCH', {} if count == 1 else {'etags': etags})
        self.progress('Conferma finale del trasferimento…')
        completed = self.request('/api/1/transfers/' + identifier, 'PATCH', {'status': 'completed'})
        data = completed.get('data', {})
        link = (data.get('link') or {}).get('download_url')
        if not valid_link(link):
            raise RuntimeError('SwissTransfer non ha restituito un link finale valido. Nessun successo registrato.')
        return {'link': link, 'expires_at': expires,
                'transfer_id': identifier, 'max_download': 250, 'duration': 15}

def upload(path, email, prompt, progress, byte_progress=None):
    return Client(prompt, progress, byte_progress).upload(path, email)
