"""Panel runtime mode.

Upstream OLSPanel detected "standalone" mode (panel served by its own
listener instead of an OpenLiteSpeed vhost) by checking for the closed
/usr/local/bin/olspanelcp binary. Uberpanel serves the panel with
gunicorn instead, so the mode is decided by the port file the installer
writes.
"""
import os

PORT_FILE = "/etc/olspanel/port"


def is_standalone():
    return os.path.isfile(PORT_FILE)
