#!/bin/sh
# Builds the PGEE images and pushes them to <PGEE_REGISTRY>/postgresql-ee-testing.
# Writes images.txt for smoke.sh and promote.sh, one line per image:
#   <repository>@<digest> <tag reference> <tag reference> ...
#
#   APT_SOURCES, APT_AUTH, APT_KEYRING  files for the CYBERTEC repository,
#                      see pgee/apt/*.example (APT_AUTH, APT_KEYRING optional)
#   BASE_IMAGE_PREFIX  e.g. registry.example.com/dockerhub/library/
#   PGEE_BASE_IMAGES   e.g. ubuntu:noble; tags are resolved to digests here
#   PGEE_HTTP_PROXY, PGEE_HTTPS_PROXY, PGEE_NO_PROXY  proxy for apt in the build
#   PLATFORMS          default linux/amd64
#   BAKE_TARGETS       default "default" (all PGEE targets)
#   BAKE_EXTRA_ARGS    passed to bake, e.g. --set *.args.PGEE_ALLOW_DEMO=true
set -eu
. pgee/ci/buildx-setup.sh

# Bake only reads secret files inside the context without --allow; _*/ is
# in .gitignore. Removed again on exit, the build directory may be reused.
trap 'rm -rf _pgee' EXIT
mkdir -p _pgee
cp "${APT_SOURCES:?file with the deb822 source of the CYBERTEC repository}" _pgee/ci.sources
export aptSources=_pgee/ci.sources
if [ -n "${APT_AUTH:-}" ]; then
	cp "$APT_AUTH" _pgee/ci.auth
	export aptAuth=_pgee/ci.auth
fi
if [ -n "${APT_KEYRING:-}" ]; then
	cp "$APT_KEYRING" _pgee/ci.asc
	export aptKeyring=_pgee/ci.asc
fi

export pgEdition=ee
export environment=testing
export registry="$PGEE_REGISTRY"
export revision="${CI_COMMIT_SHA:-}"
export baseImagePrefix="${BASE_IMAGE_PREFIX:-}"
export httpProxy="${PGEE_HTTP_PROXY:-}"
export httpsProxy="${PGEE_HTTPS_PROXY:-}"
export noProxy="${PGEE_NO_PROXY:-}"

# Pin every base image to its current digest, so the build picks up the
# newest base and still records exactly which one it used.
if [ -n "${PGEE_BASE_IMAGES:-}" ]; then
	bases=
	for b in $(printf '%s' "$PGEE_BASE_IMAGES" | tr ',' ' '); do
		case $b in
		*@sha256:*) ;;
		*) b="$b@$(docker buildx imagetools inspect "$baseImagePrefix$b" --format '{{.Manifest.Digest}}')" ;;
		esac
		bases="${bases:+$bases,}$b"
	done
	export pgeeBaseImages="$bases"
	echo "Base images: $pgeeBaseImages"
fi

# shellcheck disable=SC2086 # lists of targets and arguments
docker buildx bake --push --metadata-file metadata.json \
	--set "*.platform=${PLATFORMS:-linux/amd64}" ${BAKE_EXTRA_ARGS:-} \
	${BAKE_TARGETS:-default}

# Bake writes one object per target with "containerimage.digest" and
# "image.name" (comma-separated tags).
awk '
	/^  "[^"]+": \{/ { d = ""; n = "" }
	/^    "containerimage\.digest": / { d = $2; gsub(/[",]/, "", d) }
	/^    "image\.name": / { n = $2; gsub(/"/, "", n); gsub(/,$/, "", n) }
	/^  \}/ {
		if (d == "" || n == "") { print "no digest or name in metadata.json" > "/dev/stderr"; exit 1 }
		split(n, t, ",")
		repo = t[1]; sub(/:[^:\/]*$/, "", repo)
		gsub(/,/, " ", n)
		print repo "@" d, n
	}
' metadata.json >images.txt
cat images.txt
