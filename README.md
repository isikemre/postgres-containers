# Encrypted PostgreSQL images for CloudNativePG

[![PGEE](https://github.com/isikemre/postgres-containers/actions/workflows/pgee.yml/badge.svg)](https://github.com/isikemre/postgres-containers/actions/workflows/pgee.yml)

This repository builds [CloudNativePG](https://cloudnative-pg.io) (CNPG) images
with [CYBERTEC PostgreSQL Enterprise Edition](https://www.cybertec-postgresql.com)
(PGEE) instead of community PostgreSQL. Every cluster you create with them is
encrypted on disk with Transparent Data Encryption (TDE). The CNPG operator
stays as it is.

It is a fork of
[cloudnative-pg/postgres-containers](https://github.com/cloudnative-pg/postgres-containers)
and follows it by itself. Every night it merges the changes from CNPG, picks up
new PGEE builds, and builds and tests the images.

You build the images yourself and push them to your own registry. PGEE needs a
CYBERTEC subscription, so this repository contains no packages and publishes no
images.

## Quick start

You need Docker with buildx and access to the CYBERTEC repository.

1. Describe your package repository. Copy the two templates and fill in your
   login. Git ignores `_pgee/`.

   ```bash
   mkdir -p _pgee
   cp pgee/examples/cybertec.sources pgee/examples/auth.conf _pgee/
   ```

2. Build the images and push them.

   ```bash
   docker login registry.example.com
   export PGEE_REGISTRY=registry.example.com/db
   export APT_SOURCES=_pgee/cybertec.sources APT_AUTH=_pgee/auth.conf
   pgee/ci/build.sh     # push to registry.example.com/db/postgresql-ee-testing
   pgee/ci/smoke.sh     # test encryption, replication and pg_rewind
   pgee/ci/promote.sh   # copy to registry.example.com/db/postgresql-ee
   ```

3. Create the encryption key and a cluster. Store a copy of the key outside
   Kubernetes first. Without it, the database and all backups are lost.

   ```bash
   openssl rand -hex 32 >_pgee/tde.key
   kubectl create secret generic pgee-tde-key --from-file=key=_pgee/tde.key
   kubectl apply -f pgee/examples/cluster-secret.yaml
   ```

No subscription yet? Use the `public` repository named in
[`cybertec.sources`](pgee/examples/cybertec.sources) and set
`PGEE_ALLOW_DEMO=true`. The demo packages allow 1 GB per table.

## Images

| Tag | Changes |
|---|---|
| `17-minimal-noble` | with every build |
| `17.12-minimal-noble` | with every build of 17.12 |
| `17.12-202612290200-minimal-noble` | never |

`minimal` is PostgreSQL alone. `standard` adds all locales, pgAudit, pgvector
and pg_failover_slots, plus JIT for PostgreSQL 18. The base is Ubuntu 24.04. Set
`PGEE_BASE_IMAGES=debian:trixie-slim` to use Debian.

## Nightly builds in your GitLab

The included pipeline runs in a self-managed GitLab, also without direct
internet access. An HTTP proxy and a registry such as Harbor are enough.

```mermaid
flowchart LR
  cnpg["CNPG<br>original on GitHub"] -->|checked every night| gitlab
  subgraph net [Your network]
    apt["Package repository<br>PGEE"] --> gitlab["GitLab<br>builds and tests"]
    gitlab --> registry["Registry<br>new images"]
    registry -.->|by hand| cluster["Clusters<br>Kubernetes"]
  end
```

New images reach your registry only after they pass the test. Your clusters
change only when you apply the new image catalog. See
[Set up GitLab](pgee/docs/gitlab.md).

## Before you go to production

- Read [Operations](pgee/docs/operations.md). It covers keys, backups, restores
  and major upgrades.
- TDE protects files on disk: data, WAL and physical backups. A `pg_dump` is
  plain text.
- An existing cluster cannot be encrypted in place. Import it into a new one.
- CNPG supports community PostgreSQL only. Ask CYBERTEC for a written support
  statement for PGEE on CNPG.

## How the fork stays current

CNPG's build files are not modified, so merges have nothing to conflict with.
[`render.sh`](pgee/ci/render.sh) derives [`pgee/Dockerfile`](pgee/Dockerfile)
from CNPG's `Dockerfile` and stops with an error if it no longer recognizes it.
Everything PGEE needs is in [`pgee/`](pgee).

## License

The code is under the [Apache License 2.0](LICENSE), like the original. PGEE is
commercial software from CYBERTEC. This project is not affiliated with CYBERTEC
or CloudNativePG.
