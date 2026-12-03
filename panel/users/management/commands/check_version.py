from django.core.management.base import BaseCommand

from users.function import check_for_update


class Command(BaseCommand):
    help = "Check GitHub for a newer signed Uberpanel release (delegates to uberpanel-update)."

    def handle(self, *args, **kwargs):
        latest = check_for_update()
        self.stdout.write(f"latest release: {latest or 'unknown'}")
