#!/bin/sh
# Brings the current branch up to date, as at most two commits:
#
#   1. merges the main branch of CNPG's postgres-containers and renders
#      pgee/Dockerfile again
#   2. sets pgeeVersions to the newest builds in the CYBERTEC repository
#
# Does nothing if both are current. Fails without touching a remote if a merge
# conflict is left or CNPG's Dockerfile changed too much for render.sh.
# Needs git and apt (Debian or Ubuntu), but no root.
#
#   UPSTREAM_URL               default: CNPG's repository on GitHub
#   APT_SOURCES, APT_AUTH, APT_KEYRING, PGEE_HTTP_PROXY, PGEE_HTTPS_PROXY,
#   PGEE_NO_PROXY              as for build.sh
set -eu
cd "$(dirname "$0")/../.."

upstream=${UPSTREAM_URL:-https://github.com/cloudnative-pg/postgres-containers.git}
bake=pgee/docker-bake.hcl

proxied() {
	env http_proxy="${PGEE_HTTP_PROXY:-${http_proxy:-}}" \
		https_proxy="${PGEE_HTTPS_PROXY:-${https_proxy:-}}" \
		no_proxy="${PGEE_NO_PROXY:-${no_proxy:-}}" "$@"
}

[ -z "$(git status --porcelain --untracked-files=no)" ] || {
	echo "the working tree has uncommitted changes" >&2
	exit 1
}

# 1. CloudNativePG
proxied git fetch --quiet --no-tags "$upstream" main
new=$(git rev-parse FETCH_HEAD)
if git merge-base --is-ancestor "$new" HEAD; then
	echo "CloudNativePG: up to date"
else
	# README.md stays ours (.gitattributes). Conflicts are reported below.
	git -c merge.ours.driver=true merge --quiet --no-ff --no-commit "$new" >/dev/null || true
	[ "$(git rev-parse --verify --quiet MERGE_HEAD)" = "$new" ] || exit 1
	# CNPG's workflows publish CNPG's images. This repository leaves them out.
	git ls-files .github/workflows | sort -u | grep -v '/pgee\.yml$' | xargs -r git rm --quiet --force
	conflicts=$(git diff --name-only --diff-filter=U)
	[ -z "$conflicts" ] || {
		echo "merge conflict with CloudNativePG, resolve by hand:" "$conflicts" >&2
		exit 1
	}
	sh pgee/ci/render.sh
	git add pgee/Dockerfile
	git commit --quiet -m "Merge CloudNativePG postgres-containers $(git rev-parse --short "$new")"
	echo "CloudNativePG: merged $(git rev-parse --short "$new")"
fi

# 2. CYBERTEC, with an apt configuration of its own
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/parts" "$tmp/lists/partial" "$tmp/cache"
. /etc/os-release
cp "${APT_KEYRING:-pgee/cybertec.asc}" "$tmp/key.asc"
sed -e "s/@VERSION_CODENAME@/$VERSION_CODENAME/g" -e "s|/etc/apt/keyrings/custom.asc|$tmp/key.asc|" \
	"${APT_SOURCES:?file with the CYBERTEC repository, see pgee/examples/cybertec.sources}" >"$tmp/parts/pgee.sources"
cat >"$tmp/apt.conf" <<-CONF
	Dir::Etc::SourceList "/dev/null";
	Dir::Etc::SourceParts "$tmp/parts";
	Dir::Etc::Netrc "${APT_AUTH:-/dev/null}";
	Dir::State::Lists "$tmp/lists";
	Dir::Cache "$tmp/cache";
	APT::Sandbox::User "root";
CONF
export APT_CONFIG="$tmp/apt.conf"
proxied apt-get update -qq -o APT::Update::Error-Mode=any

bumps=
majors=$(sed -n '/^pgeeVersions = \[/,/^\]/s/^ *"\([0-9]*\)\..*/\1/p' "$bake")
for major in $majors; do
	old=$(sed -n "/^pgeeVersions = \[/,/^\]/s/^ *\"\($major\.[^\"]*\)\".*/\1/p" "$bake")
	# "17.12ee1.4.9-2.pgee24.04" -> "17.12ee1.4.9"
	new=$(apt-cache policy "postgresql-${major}ee" | sed -n 's/^ *Candidate: \([0-9.]*ee[0-9.]*\).*/\1/p')
	[ -n "$new" ] || {
		echo "the CYBERTEC repository has no postgresql-${major}ee" >&2
		exit 1
	}
	if [ "$old" != "$new" ]; then
		sed -i "/^pgeeVersions = \[/,/^\]/s/\"$old\"/\"$new\"/" "$bake"
		bumps="${bumps:+$bumps, }$old -> $new"
	fi
done
if [ -n "$bumps" ]; then
	git commit --quiet -m "Update PGEE: $bumps" "$bake"
	echo "PGEE: $bumps"
else
	echo "PGEE: up to date"
fi

latest=$(apt-cache pkgnames postgresql- | sed -n 's/^postgresql-\([0-9]*\)ee$/\1/p' | sort -n | tail -n 1)
if [ "$latest" -gt "$(echo "$majors" | sort -n | tail -n 1)" ]; then
	echo "NOTE: PostgreSQL $latest is available. Add it to pgeeVersions when you want it."
fi
