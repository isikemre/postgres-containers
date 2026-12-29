#!/bin/sh
# Build step, after the PGEE packages: installs the initdb wrapper and the key
# command, and checks that the packages fit.
set -eu
here=$(dirname "$0")
bin=/usr/lib/postgresql/$PG_MAJOR/bin

die() {
	echo "pgee: $*" >&2
	exit 1
}
version() { dpkg-query -W -f '${Version}' "$1"; }

sed "s|@PG_BINDIR@|$bin|g" "$here/initdb" >/usr/local/bin/initdb
chmod 0755 /usr/local/bin/initdb
install -m 0755 "$here/pgee-tde-key" /usr/local/bin/pgee-tde-key

# CNPG calls initdb through PATH, so the wrapper has to come first.
[ "$(command -v initdb)" = /usr/local/bin/initdb ] || die "the initdb wrapper is not first in PATH"
"$bin/initdb" --help | grep -q -- --encryption-key-command || die "this initdb has no TDE support"
# pgee_key_manager works with pg_rewind since 2026.10.
dpkg --compare-versions "$(version pgee-key-manager)" ge 2026.10~ || die "pgee-key-manager 2026.10 or newer is required"

case $(version "postgresql-${PG_MAJOR}ee") in
*~demo*) [ "$PGEE_ALLOW_DEMO" = true ] ||
	die "these are demo packages, limited to 1 GB per table (PGEE_ALLOW_DEMO=true for tests)" ;;
esac
