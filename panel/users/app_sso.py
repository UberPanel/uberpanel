"""One-minute bearer tickets; credentials never pass through the browser."""
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import tempfile
import time

from django.conf import settings
from django.http import JsonResponse
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_POST

TTL = 60


def _directory():
    directory = Path(settings.BASE_DIR) / 'etc' / 'app-sso'
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    directory.chmod(0o700)
    return directory


def issue(purpose, username, password):
    directory = _directory()
    now = time.time()
    for path in directory.iterdir():
        try:
            if path.stat().st_mtime < now - TTL:
                path.unlink()
        except FileNotFoundError:
            pass
    ticket = secrets.token_hex(32)
    fd, filename = tempfile.mkstemp(dir=directory)
    try:
        with os.fdopen(fd, 'w') as stream:
            json.dump({'purpose': purpose, 'username': username, 'password': password,
                       'expires': now + TTL}, stream)
        os.replace(filename, directory / hashlib.sha256(ticket.encode()).hexdigest())
    finally:
        if os.path.exists(filename):
            os.unlink(filename)
    return ticket


def consume(ticket, purpose):
    if not re.fullmatch(r'[0-9a-f]{64}', ticket):
        return None
    directory = _directory()
    original = directory / hashlib.sha256(ticket.encode()).hexdigest()
    claim = directory / ('claimed-' + secrets.token_hex(16))
    try:
        # Atomic rename gives exactly one caller ownership, across all workers.
        original.rename(claim)
    except FileNotFoundError:
        return None
    try:
        data = json.loads(claim.read_text())
        if data['expires'] <= time.time() or data['purpose'] != purpose:
            return None
        return {'username': data['username'], 'password': data['password']}
    finally:
        claim.unlink(missing_ok=True)


@csrf_exempt
@require_POST
def redeem(request):
    try:
        peer = ipaddress.ip_address(request.META.get('REMOTE_ADDR', ''))
        peer = getattr(peer, 'ipv4_mapped', None) or peer
    except ValueError:
        peer = None
    if peer is None or not peer.is_loopback:
        return JsonResponse({'error': 'Loopback only'}, status=403)
    data = consume(request.POST.get('token', ''), request.POST.get('purpose', ''))
    response = JsonResponse(data if data else {'error': 'Invalid or expired ticket'}, status=200 if data else 403)
    response['Cache-Control'] = 'no-store'
    response['Referrer-Policy'] = 'no-referrer'
    return response
