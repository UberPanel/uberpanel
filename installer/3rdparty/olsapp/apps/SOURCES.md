Application archives are pinned in sources.json and checked with SHA256 before
extraction. WordPress comes from downloads.wordpress.org; phpBB comes from its
official release server (checksum published on phpbb.com/downloads/). Laravel
12 (compatible with Debian 12's PHP 8.2) and Silverstripe 6 source archives use
commit URLs from their official Packagist package metadata. Their dependencies
are pinned in the bundled composer.lock files, also covered by SHA256.

Composer runs as the hosting account, never root. Package scripts are disabled;
only the explicit framework setup commands run. Silverstripe requires PHP 8.3+
for the website and uses the installed LiteSpeed PHP 8.3 CLI for Composer/build
commands, independently of Debian's panel CGI version. Locks are resolved on PHP
8.3 so they cannot silently require a newer runtime. The Laravel framework is installed without a
frontend build or an authentication starter kit.

Updating a pin requires downloading the official archive, checking provenance,
recording its SHA256 and directory, regenerating the lock on the minimum supported
PHP version, updating lock_sha256, and repeating VM installation tests. Do not
substitute mirrors or unversioned latest URLs.
