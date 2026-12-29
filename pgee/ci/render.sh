#!/bin/sh
# Writes pgee/Dockerfile from CloudNativePG's Dockerfile. CNPG's file stays
# untouched, so merging upstream never conflicts and every upstream change
# reaches the PGEE images. Four things differ:
#
#   - each package step mounts the CYBERTEC repository as build secrets
#   - the PGDG repository is not added
#   - postgresql-NNee and pgee-key-manager replace postgresql-NN
#   - the deprecated "system" image is left out
#
# Fails if CNPG's Dockerfile no longer has the lines it looks for.
#
#   pgee/ci/render.sh           write pgee/Dockerfile
#   pgee/ci/render.sh --check   only check that it is up to date
set -eu
cd "$(dirname "$0")/../.."

out=$(mktemp)
trap 'rm -f "$out"' EXIT

awk '
BEGIN { print "# Generated from ../Dockerfile by pgee/ci/render.sh. Do not edit." }
/^FROM standard AS system/ { exit }
/^RUN apt-get update && \\$/ {
	run++
	print "ARG PGEE_ALLOW_DEMO=false"
	print "RUN --mount=type=bind,source=pgee/image,target=/run/pgee \\"
	print "    --mount=type=secret,id=apt_sources,required=true \\"
	print "    --mount=type=secret,id=apt_auth,target=/etc/apt/auth.conf.d/pgee.conf \\"
	print "    --mount=type=secret,id=apt_keyring,target=/etc/apt/keyrings/custom.asc,mode=0444 \\"
	print "    sh /run/pgee/add-repo.sh && \\"
	print "    apt-get update && \\"
	next
}
/\/apt\.postgresql\.org\.sh / { pgdg++; next }
/"postgresql-\$\{PG_MAJOR\}=\$\{PG_VERSION\}\*" && \\$/ {
	pkg++
	sub(/"postgresql-\$\{PG_MAJOR\}=\$\{PG_VERSION\}\*"/, "\"postgresql-${PG_MAJOR}ee=${PG_VERSION}*\" pgee-key-manager")
	print
	print "    sh /run/pgee/setup.sh && \\"
	next
}
/^ *rm -rf \/var\/lib\/apt\/lists\/\* / { clean++; print $0 " /etc/apt/sources.list.d/pgee.sources"; next }
{ print }
END {
	if (run != 2 || pgdg != 1 || pkg != 1 || clean != 2) {
		printf "CNPG changed its Dockerfile, adapt pgee/ci/render.sh (run=%d pgdg=%d pkg=%d clean=%d)\n", run, pgdg, pkg, clean >"/dev/stderr"
		exit 1
	}
}' Dockerfile >"$out"

if [ "${1:-}" = --check ]; then
	cmp -s "$out" pgee/Dockerfile || {
		echo "pgee/Dockerfile is out of date, run pgee/ci/render.sh" >&2
		exit 1
	}
else
	cat "$out" >pgee/Dockerfile
fi
