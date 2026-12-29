#!/bin/sh
# Sourced by the other scripts: logs in to the registry, trusts INTERNAL_CA and
# creates the buildx builder "pgee".
#
#   PGEE_REGISTRY       e.g. registry.example.com/db
#   REGISTRY_USER, REGISTRY_PASSWORD
#                       replace ~/.docker/config.json. Leave them unset to use
#                       your own "docker login"
#   INTERNAL_CA         optional file: CA certificate of the registry
#   BUILDKIT_IMAGE      default moby/buildkit:buildx-stable-1
#   BUILDX_CREATE_ARGS  replaces the driver arguments of "docker buildx create",
#                       e.g. "--driver remote tcp://buildkitd.ci:1234"

: "${PGEE_REGISTRY:?set PGEE_REGISTRY, e.g. registry.example.com/db}"
export PGEE_REGISTRY BUILDX_BUILDER=pgee
registry_host=${PGEE_REGISTRY%%/*}

# "docker login" would make the Docker daemon contact the registry, and the
# daemon may not trust INTERNAL_CA.
if [ -n "${REGISTRY_USER:-}" ]; then
	mkdir -p ~/.docker
	printf '{"auths":{"%s":{"auth":"%s"}}}\n' "$registry_host" \
		"$(printf '%s:%s' "$REGISTRY_USER" "${REGISTRY_PASSWORD:?}" | base64 | tr -d '\n')" >~/.docker/config.json
fi

buildkitd_toml=$(mktemp)
if [ -n "${INTERNAL_CA:-}" ]; then
	# For buildx itself. Go reads these directories on top of the system bundle.
	ca_dir=$(mktemp -d)
	cp "$INTERNAL_CA" "$ca_dir/internal-ca.crt"
	export SSL_CERT_DIR="$ca_dir:/etc/ssl/certs"
	# For BuildKit
	mirror=${BASE_IMAGE_PREFIX:-}
	for host in $(printf '%s\n' "$registry_host" "${mirror%%/*}" | sort -u); do
		printf '[registry."%s"]\n  ca = ["%s"]\n' "$host" "$INTERNAL_CA" >>"$buildkitd_toml"
	done
fi

if docker buildx inspect pgee >/dev/null 2>&1; then
	:
elif [ -n "${BUILDX_CREATE_ARGS:-}" ]; then
	# shellcheck disable=SC2086 # a list of arguments
	docker buildx create --name pgee $BUILDX_CREATE_ARGS >/dev/null
else
	docker buildx create --name pgee --driver docker-container \
		--driver-opt "image=${BUILDKIT_IMAGE:-moby/buildkit:buildx-stable-1}" \
		--buildkitd-config "$buildkitd_toml" >/dev/null
fi
docker buildx inspect --bootstrap >/dev/null
