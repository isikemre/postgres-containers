#!/bin/sh
# GitLab job "update": runs update.sh and opens a merge request with the
# result. The merge request merges itself once its pipeline has passed.
#
#   PGEE_SYNC_TOKEN   project access token, role Maintainer, scope write_repository
#   SYNC_AUTO_MERGE   "false" leaves the merge to a person
set -eu
: "${PGEE_SYNC_TOKEN:?project access token with write_repository}"
branch=pgee/upstream-sync

if ! command -v git >/dev/null; then
	export http_proxy="${PGEE_HTTP_PROXY:-}" https_proxy="${PGEE_HTTPS_PROXY:-}" no_proxy="${PGEE_NO_PROXY:-}"
	apt-get update -qq
	apt-get install -qq -y --no-install-recommends git ca-certificates >/dev/null
	unset http_proxy https_proxy no_proxy
fi
git config --global --add safe.directory "$PWD"
git config --global user.name "PGEE update"
git config --global user.email "pgee-update@$CI_SERVER_HOST"

git checkout --quiet -B "$branch" "$CI_COMMIT_SHA"
sh pgee/ci/update.sh
[ "$(git rev-parse HEAD)" != "$CI_COMMIT_SHA" ] || exit 0

set -- -o merge_request.create -o "merge_request.target=$CI_DEFAULT_BRANCH" \
	-o merge_request.remove_source_branch -o "merge_request.title=Update CloudNativePG and PGEE"
if [ "${SYNC_AUTO_MERGE:-true}" = true ]; then
	# auto_merge since GitLab 17.11, merge_when_pipeline_succeeds before
	set -- "$@" -o merge_request.auto_merge -o merge_request.merge_when_pipeline_succeeds
fi
# The runner passes the CA of a GitLab with an internal certificate.
if [ -n "${CI_SERVER_TLS_CA_FILE:-}" ]; then export GIT_SSL_CAINFO="$CI_SERVER_TLS_CA_FILE"; fi
git push --quiet --force "$@" \
	"$CI_SERVER_PROTOCOL://pgee-update:$PGEE_SYNC_TOKEN@$CI_SERVER_HOST:$CI_SERVER_PORT/$CI_PROJECT_PATH.git" \
	"HEAD:refs/heads/$branch"
