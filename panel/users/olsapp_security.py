"""Account-bound olsapp handoff and request-lifetime API capabilities."""
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import pwd
import secrets
import time

from django.conf import settings
from django.core.exceptions import PermissionDenied
from django.contrib.auth import get_user_model


API_VIEWS = frozenset({'home', 'domain_list', 'db_make'})


def account(request):
    user = request.user
    if not user.is_authenticated or not user.is_active:
        raise PermissionDenied('A hosting account is required.')
    from .database import get_user_data_by_id
    if get_user_data_by_id(user.id).get('whm') != 0:
        raise PermissionDenied('Open the installer from a hosting account.')
    try:
        entry = pwd.getpwnam(user.username)
    except KeyError as exc:
        raise PermissionDenied('Hosting system account is unavailable.') from exc
    if entry.pw_uid == 0 or entry.pw_dir != '/home/' + user.username:
        raise PermissionDenied('Invalid hosting system account.')
    return entry


def binding(request):
    if not request.session.session_key:
        request.session.save()
    return hashlib.sha256(request.session.session_key.encode()).hexdigest()


def session_directory(entry):
    # The parent is root-controlled: accounts cannot replace another account's entry.
    parent = Path('/var/lib/uberpanel/olsapp-sessions')
    parent.mkdir(mode=0o711, parents=True, exist_ok=True)
    directory = parent / str(entry.pw_uid)
    try:
        directory.mkdir(mode=0o700)
    except FileExistsError:
        pass
    fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        owner = os.fstat(fd).st_uid
        if owner not in (0, entry.pw_uid):
            raise PermissionDenied('Invalid installer session directory.')
        os.fchown(fd, entry.pw_uid, entry.pw_gid)
        os.fchmod(fd, 0o700)
    finally:
        os.close(fd)
    return str(directory)


def private_metadata(entry):
    """Repair the old world-readable metadata without following account symlinks."""
    home = os.open(entry.pw_dir, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    directory = None
    try:
        try:
            os.mkdir('.olsapp', 0o700, dir_fd=home)
        except FileExistsError:
            pass
        directory = os.open('.olsapp', os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=home)
        if os.fstat(directory).st_uid not in (0, entry.pw_uid):
            raise PermissionDenied('Invalid installer metadata owner.')
        os.fchown(directory, entry.pw_uid, entry.pw_gid)
        os.fchmod(directory, 0o700)
        for name in ('metadata.sqlite', 'metadata.sqlite-wal', 'metadata.sqlite-shm', 'metadata.sqlite-journal'):
            try:
                fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK |
                             (os.O_CREAT if name == 'metadata.sqlite' else 0), 0o600, dir_fd=directory)
            except FileNotFoundError:
                continue
            try:
                import stat
                info = os.fstat(fd)
                if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid not in (0, entry.pw_uid):
                    raise PermissionDenied('Invalid installer metadata file.')
                os.fchown(fd, entry.pw_uid, entry.pw_gid)
                os.fchmod(fd, 0o600)
            finally:
                os.close(fd)
    finally:
        if directory is not None:
            os.close(directory)
        os.close(home)


def capability_directory():
    directory = Path(settings.BASE_DIR) / 'etc' / 'olsapp-api'
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    directory.chmod(0o700)
    return directory


@contextmanager
def execution(request):
    entry = account(request)
    try:
        private_metadata(entry)
    except OSError as exc:
        raise PermissionDenied('Installer metadata must be a private directory.') from exc
    directory = capability_directory()
    now = time.time()
    for old in directory.iterdir():
        try:
            if old.stat().st_mtime < now - 900:
                old.unlink()
        except FileNotFoundError:
            pass
    token = secrets.token_hex(32)
    path = directory / hashlib.sha256(token.encode()).hexdigest()
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    with os.fdopen(fd, 'w') as stream:
        json.dump({'user_id': request.user.pk, 'expires': now + 900}, stream)
    try:
        yield entry, {'UBERPANEL_OLSAPP_API': token,
                      'UBERPANEL_OLSAPP_BINDING': binding(request),
                      'UBERPANEL_OLSAPP_SESSIONS': session_directory(entry)}
    finally:
        path.unlink(missing_ok=True)


def api_account(request, view_name):
    if request.method != 'POST' or view_name not in API_VIEWS:
        raise PermissionDenied('Installer API operation is not allowed.')
    import ipaddress
    try:
        peer = ipaddress.ip_address(request.META.get('REMOTE_ADDR', ''))
        peer = getattr(peer, 'ipv4_mapped', None) or peer
        if not peer.is_loopback:
            raise ValueError()
    except ValueError as exc:
        raise PermissionDenied('Loopback only.') from exc
    token = request.META.get('HTTP_X_UBERPANEL_OLSAPP', '')
    import re
    if not re.fullmatch('[0-9a-f]{64}', token):
        raise PermissionDenied('Invalid installer capability.')
    path = capability_directory() / hashlib.sha256(token.encode()).hexdigest()
    try:
        data = json.loads(path.read_text())
        if data['expires'] <= time.time():
            raise ValueError()
        user = get_user_model().objects.get(pk=data['user_id'], is_active=True)
    except (OSError, ValueError, KeyError, get_user_model().DoesNotExist) as exc:
        raise PermissionDenied('Invalid or expired installer capability.') from exc
    request.user = user
    account(request)
    if view_name == 'db_make':
        # These values become SQL identifiers in the legacy database helper.
        for field in ('dbname', 'dbuser'):
            value = request.POST.get(field, '')
            if not re.fullmatch('[a-zA-Z0-9_]{2,40}', value) or len(user.username + '_' + value) > 64:
                raise PermissionDenied('Invalid installer database identifier.')
    return user
