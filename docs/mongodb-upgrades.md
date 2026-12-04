# Explicit MongoDB series upgrades

The optional MongoDB vendor remains an administrator's choice. Installing or
updating UberPanel never switches an existing MongoDB release series. The separate
root command below implements a standalone **8.0 → 9.0 on Debian 12 amd64** path.
Debian 13 starts on 9.0; it has no vendor-supported 8.x source and the command
refuses that OS before opening credentials or preparing a backup. Replica sets,
sharded deployments, custom data paths/listeners and other series are refused.

Upstream requirements and compatibility guidance:
[platform support](https://www.mongodb.com/docs/community-platform-support/),
[standalone 8.0 → 9.0 upgrade](https://www.mongodb.com/docs/manual/release-notes/9.0-upgrade-from-8.0-standalone/).
Review application/driver compatibility and upgrade the source to the latest
available 8.0 patch first. The command requires stable FCV 8.0, authorization,
localhost binding, the default port and `/var/lib/mongodb`.

Stop every application/client writer and disable jobs that reconnect automatically.
The acknowledgments are operator assertions; the command cannot discover all
writers or decide application compatibility. Schedule downtime and take an
independent, verified off-host backup before proceeding.

Create `/root/mongodb-upgrade-credentials.json`, owned by root with mode 0600 and
one hard link, containing `username` and `password` strings for an administrator
with access to all databases. Edit it locally; never place passwords in shell
arguments, repository files or reports. Then run:

```sh
python3 /usr/local/olspanel/mypanel/scripts/upgrade_mongodb.py \
  --to 9.0 --credentials /root/mongodb-upgrade-credentials.json \
  --backup-dir /root/mongodb-before-9 \
  --clients-stopped --compatibility-reviewed
```

The backup path must be new, absolute and outside the data directory. Space checks
reserve twice the data size plus 512 MiB for the cold snapshot and packages.
Unknown MongoDB source definitions, data-directory links and an existing target
repository cause refusal. The private backup retains database hashes, configuration,
original installed packages and their SHA256SUMS, repository state, data ownership
and a cold copy made with MongoDB stopped. Original packages must still be
available from the configured repository; download failure occurs before stopping
MongoDB. Treat the whole backup as sensitive and store it off-host.

The command installs matched 9.0 package versions from MongoDB's official signed
repository, verifies authenticated database hashes and retains FCV 8.0. A SUCCESS
file records completion. Verify each application's authentication, reads, indexes
and writes before reconnecting clients. Finalizing FCV is a separate manual
compatibility decision; UberPanel does not do it. A same-series rerun is refused.

## Recovery limits

On any failure keep writers stopped, preserve the log and both data generations,
and inspect the reported phase. No automatic binary downgrade or restoration is
attempted. A package failure leaves a **runtime** service mask; it does not survive
a reboot. Do not reboot or let monitoring start an uncertain deployment.
A failure after startup can leave 9.0 running; stop it before examining recovery.
Never start an 8.0 binary against the data directory touched by 9.0.

For cold recovery, stop/mask MongoDB, preserve the upgraded directory under a new
name, restore the cold `data/` copy to `/var/lib/mongodb`, restore its recorded
ownership and the saved `mongod.conf`, remove the new repository and restore the
old source definition. Verify SHA256SUMS, reinstall the saved original `.deb`
packages together using apt's explicit `--allow-downgrades`, unmask and start.
Authenticate and verify original data before allowing writers. Perform these steps
only after inspecting the actual backup and repository state; paths are not a
universal copy/paste recovery script. Recovery discards writes after the snapshot.
Retain separate credentials and off-host backups. Panel code rollback does not
reverse packages, repositories, FCV or database changes.

## Verified scope

Disposable Debian 12: 8.0.38 → 9.0.8; authenticated database hashes unchanged,
FCV 8.0 retained, application-user authentication, two original documents, a
counter index and subsequent write/read passed. Original package checksums and
ownership metadata passed. Same-series rerun refusal passed. Cold restoration to
8.0.38 using the saved packages and snapshot preserved authentication and documents.
Historical logs: `/dev/shm/uberpanel-completion-mongodb12{b,-verify,-recovery}.log`.
These results do not establish support for clusters, custom installations, FCV
finalization, every patch version, or an upgrade source on Debian 13.
