#!/bin/sh
# Build step: adds the CYBERTEC repository from the apt_sources build secret.
# The Dockerfile removes it again in the same layer.
set -eu

# The base images have no CA certificates, and the repository uses HTTPS.
if [ ! -e /etc/ssl/certs/ca-certificates.crt ]; then
	apt-get update
	apt-get install -y --no-install-recommends ca-certificates
fi

. /etc/os-release
sed "s/@VERSION_CODENAME@/$VERSION_CODENAME/g" /run/secrets/apt_sources >/etc/apt/sources.list.d/pgee.sources
