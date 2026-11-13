#!/bin/sh
# Nightly sync, runs as root in a Debian/Ubuntu image:
#  1. merges the main branch of upstream CloudNativePG postgres-containers
#  2. raises pgeeVersions in docker-bake.hcl to the newest minor release per
#     major version in the CYBERTEC repository (new major versions are only
#     reported, adding one is a decision)
# If either changed something, it pushes the branch SYNC_BRANCH and opens a
# merge request that merges itself once its pipeline (build, smoke test) has
# passed. A merge conflict fails the job, someone has to resolve it.
#
#   PGEE_SYNC_TOKEN    project access token, role Maintainer, scope write_repository
#   UPSTREAM_URL       default https://github.com/cloudnative-pg/postgres-containers.git
#   SYNC_BRANCH        default pgee/upstream-sync
#   SYNC_AUTO_MERGE    default true
#   APT_SOURCES, APT_AUTH, APT_KEYRING, INTERNAL_CA, PGEE_HTTP(S)_PROXY,
#   PGEE_NO_PROXY      as for build.sh
set -eu

: "${PGEE_SYNC_TOKEN:?project access token with write_repository}"
upstream=${UPSTREAM_URL:-https://github.com/cloudnative-pg/postgres-containers.git}
branch=${SYNC_BRANCH:-pgee/upstream-sync}
target=${CI_DEFAULT_BRANCH:-main}
push_url=${SYNC_PUSH_URL:-${CI_SERVER_PROTOCOL}://pgee-sync:${PGEE_SYNC_TOKEN}@${CI_SERVER_HOST}:${CI_SERVER_PORT}/${CI_PROJECT_PATH}.git}

# The proxy only for apt and the upstream fetch, never for GitLab itself.
proxied() {
	env http_proxy="${PGEE_HTTP_PROXY:-${http_proxy:-}}" https_proxy="${PGEE_HTTPS_PROXY:-${https_proxy:-}}" \
		no_proxy="${PGEE_NO_PROXY:-${no_proxy:-}}" "$@"
}

proxied apt-get update -qq
proxied apt-get install -qq -y --no-install-recommends git ca-certificates >/dev/null
if [ -n "${INTERNAL_CA:-}" ]; then
	cp "$INTERNAL_CA" /usr/local/share/ca-certificates/internal-ca.crt
	update-ca-certificates >/dev/null
fi
# Same repository definition as in the image build
. /etc/os-release
install -d -m 0755 /etc/apt/keyrings /etc/apt/auth.conf.d
sed "s/@VERSION_CODENAME@/$VERSION_CODENAME/g" "${APT_SOURCES:?}" >/etc/apt/sources.list.d/custom.sources
if [ -n "${APT_KEYRING:-}" ]; then install -m 0644 "$APT_KEYRING" /etc/apt/keyrings/custom.asc; fi
if [ -n "${APT_AUTH:-}" ]; then install -m 0600 "$APT_AUTH" /etc/apt/auth.conf.d/custom.conf; fi
proxied apt-get update -qq

git config --global --add safe.directory "$PWD"
git config --global user.name "PGEE sync"
git config --global user.email "pgee-sync@${CI_SERVER_HOST:-localhost}"
if [ -n "${CI_SERVER_TLS_CA_FILE:-}" ]; then
	git config --global http.sslCAInfo "$CI_SERVER_TLS_CA_FILE"
fi

git remote remove upstream 2>/dev/null || true
git remote add upstream "$upstream"
proxy=${PGEE_HTTPS_PROXY:-}
if [ -n "$proxy" ]; then git config remote.upstream.proxy "$proxy"; fi
git fetch --quiet --no-tags upstream "+refs/heads/main:refs/remotes/upstream/main"
git fetch --quiet --no-tags origin "+refs/heads/$target:refs/remotes/origin/$target"
git checkout --quiet -B "$branch" "origin/$target"

# 1. upstream
if ! git merge --no-edit -m "Merge upstream CloudNativePG postgres-containers" upstream/main; then
	echo "Merge conflict with upstream in:" >&2
	git diff --name-only --diff-filter=U >&2
	exit 1
fi

# 2. CYBERTEC minor releases
block='/^pgeeVersions = \[/,/^\]/'
bumps=
for cur in $(sed -n "$block s/^ *\"\([0-9]*\.[0-9]*\)\".*/\1/p" docker-bake.hcl); do
	major=${cur%%.*}
	new=$(apt-cache madison "postgresql-${major}ee" |
		awk -F'|' '{ v = $2; gsub(/ /, "", v); sub(/^[0-9]+:/, "", v); print v }' |
		sed -n 's/^\([0-9]*\.[0-9]*\)ee.*/\1/p' | sort -t. -k2,2n | tail -n1)
	if [ -z "$new" ]; then
		echo "postgresql-${major}ee is missing from the CYBERTEC repository" >&2
		exit 1
	fi
	if [ "${new#*.}" -gt "${cur#*.}" ]; then
		sed -i "$block s/\"$cur\"/\"$new\"/" docker-bake.hcl
		bumps="${bumps:+$bumps, }$cur -> $new"
	fi
done
if [ -n "$bumps" ]; then
	git commit --quiet -am "chore(pgee): update PGEE versions ($bumps)"
	echo "PGEE versions: $bumps"
fi
newest=$(sed -n "$block s/^ *\"\([0-9]*\)\..*/\1/p" docker-bake.hcl | sort -n | tail -n1)
for p in $(apt-cache pkgnames postgresql- | grep -E '^postgresql-[0-9]+ee$'); do
	m=${p#postgresql-}
	m=${m%ee}
	if [ "$m" -gt "$newest" ]; then
		echo "NOTE: $p is available, add it to pgeeVersions by hand once it is approved"
	fi
done

if [ -z "$(git rev-list "origin/$target..HEAD")" ]; then
	echo "Up to date with upstream and CYBERTEC, nothing to do"
	exit 0
fi
git log --oneline "origin/$target..HEAD"

set -- -o merge_request.create -o "merge_request.target=$target" \
	-o merge_request.remove_source_branch \
	-o "merge_request.title=Sync upstream CloudNativePG and CYBERTEC versions"
if [ "${SYNC_AUTO_MERGE:-true}" = true ]; then
	# auto_merge since GitLab 17.11, merge_when_pipeline_succeeds before
	set -- "$@" -o merge_request.auto_merge -o merge_request.merge_when_pipeline_succeeds
fi
git push --force "$@" "$push_url" "HEAD:refs/heads/$branch"
