# Gunicorn config for Uberpanel (replaces the closed-source olspanelcp launcher).
# Serves the Django panel over TLS on the port stored in /etc/olspanel/port.
import multiprocessing
import os
import socket

ETC = "/etc/olspanel"


def _read(name, default=None):
    try:
        with open(os.path.join(ETC, name)) as fh:
            return fh.read().strip() or default
    except OSError:
        return default


port = _read("port", "4179")


def _bind_addresses(port):
    """One dual-stack [::] socket serves IPv4 and IPv6; binding 0.0.0.0 as well
    collides on Linux (bindv6only=0). Fall back to IPv4 when IPv6 is disabled."""
    try:
        with socket.socket(socket.AF_INET6, socket.SOCK_STREAM) as s:
            s.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
            s.bind(("::", 0))
        return [f"[::]:{port}"]
    except OSError:
        return [f"0.0.0.0:{port}"]


bind = _bind_addresses(port)
certfile = os.path.join(ETC, "cert.pem")
keyfile = os.path.join(ETC, "key.pem")

wsgi_app = "user_management.wsgi:application"
chdir = os.path.dirname(os.path.abspath(__file__))
raw_env = ["DJANGO_SETTINGS_MODULE=user_management.settings", "DJANGO_ALLOW_ASYNC_UNSAFE=true"]

worker_class = "gthread"
workers = min(4, multiprocessing.cpu_count() + 1)
threads = 8
# Long-running admin actions (installs, backups, uploads up to ~1 GB) stream output.
timeout = 900
graceful_timeout = 30
limit_request_line = 8190
forwarded_allow_ips = "127.0.0.1,::1"

accesslog = "/var/log/uberpanel/access.log"
errorlog = "/var/log/uberpanel/error.log"
loglevel = "info"
