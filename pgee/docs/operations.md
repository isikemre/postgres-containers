# Operations

## How encryption works

PGEE encrypts data files and WAL with one data encryption key (DEK). `initdb`
turns encryption on and stores the command that returns the key in
`postgresql.conf`. The images bring both parts:

- [`initdb`](../image/initdb) wraps the real `initdb` and turns encryption on.
  There is no way to switch it off. CNPG calls it like any other `initdb`.
- [`pgee-tde-key`](../image/pgee-tde-key) returns the key. PostgreSQL runs it at
  every start.

Every instance, restore and replica cluster must get the same key. If the key
is missing or wrong, PostgreSQL does not start. Running instances keep running.

| CNPG operation | What it needs |
|---|---|
| New replica, failover, switchover | Nothing. The key command is copied along with the data. |
| Restore, point-in-time recovery, replica cluster | The key of the source cluster. |
| Import (`bootstrap.initdb.import`) | Nothing. The new cluster uses its own key. |

## Where the key comes from

Set these in `spec.env` of the cluster:

| Variable | Meaning |
|---|---|
| `TDE_KEY_SOURCE` | `file` or `key-manager`. Required |
| `TDE_KEY_FILE` | `file`: path to the key as hex |
| `TDE_KEY_MANAGER_ARGS` | `key-manager`: flags for `pgee_key_manager` |
| `VAULT_TOKEN_FILE` | `key-manager`: file with the Vault token. Optional |
| `TDE_KEY_BITS` | 128, 192 or 256 (default). Never change it later |

### Kubernetes Secret

The simple way, and a good fit without internet access:
[`cluster-secret.yaml`](../examples/cluster-secret.yaml).

- Store a copy of the key outside Kubernetes before you create the cluster.
- Make the Secret immutable. Otherwise a wrong edit only shows at the next
  restart.
- Restrict `get secrets` and `pods/exec` in the namespace. Both reveal the key.
  Check that etcd encrypts Secrets.
- Do not commit the key to Git in plain text.
- The key cannot be rotated. If it leaks, import the data into a new cluster
  with a new key.

### Vault or OpenBao

`pgee_key_manager` creates the key and stores it encrypted in
`$PGDATA/tdekey.json`. The password for it is in Vault:
[`cluster-vault.yaml`](../examples/cluster-vault.yaml).

- Backups contain `tdekey.json`, so a restore needs access to the same Vault
  path.
- Never delete old versions of the Vault secret. Older backups need them.
- Always set `TDE_KEY_MANAGER_ARGS`. If it is empty, every backup contains a
  usable key.

## Backups

Use the [Barman Cloud plugin](https://cloudnative-pg.io/plugin-barman-cloud/).
Data and WAL arrive encrypted in the object store.

- The key is not part of the backup when you use a Secret. Back it up yourself.
- Configuration files and backup metadata stay readable. Use TLS and
  server-side encryption as well.
- `pg_dump` output is plain text. Encrypt it yourself.
- An import writes its dumps unencrypted to the volume of the new cluster and
  deletes them afterwards.
- Encrypted WAL hardly compresses. Expect about 12 MB per 16 MB segment.

## Upgrades

Minor versions: apply the new image catalog. CNPG restarts the instances one by
one.

Major versions: the safe way is `bootstrap.initdb.import` into a new cluster.

An in-place upgrade to PostgreSQL 18 hits a PGEE bug, seen in 18.3 to
18.6ee1.5.5: `pg_upgrade` does not pass the key to
`pg_resetwal --char-signedness`. On arm64 the upgrade fails. On amd64 that step
is skipped and the upgrade works. Try it on a test cluster first and take a
fresh backup. If it fails, set the old image again. With `key-manager`, an
in-place upgrade is not possible, because `initdb` creates a new key.

## Test a cluster

[`cluster.sh`](../test/cluster.sh) checks a running cluster: encryption and key
on every instance, no plain text on disk, switchover, failover, and a new
replica. It kills the primary, so use a test cluster. Run it before you update
CNPG or move to a new major version.

```bash
pgee/test/cluster.sh <cluster> <namespace>
```

This setup was tested in November 2026 on CNPG 1.30.1 with PGEE 17.11 and
18.6, including backup, restore and point-in-time recovery.

## Do not change

Existing clusters and old backups depend on these:

- the path `/usr/local/bin/pgee-tde-key`
- the variables `TDE_KEY_SOURCE`, `TDE_KEY_FILE`, `TDE_KEY_BITS` and the key
  format
- the Secret with the key, as long as data or backups exist
