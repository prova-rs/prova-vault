# Contract

This document states what `prova-vault` guarantees to the projects that depend on it. It is the
package's spec.

Each normative statement carries a `<!-- claim: id -->` anchor. A proof in `proofs/` names the claims
it proves with `covers`. `prova attest` fails on a claim that no passing proof covers, and `prova
specs backfill` fails on a proof that no claim backs.

## Provisioning

<!-- claim: provisions-a-resource -->
`require("vault").container(ctx, opts)` starts a dev-mode Vault server and returns a table with
four fields: `client`, `url`, `token` and `container`.

<!-- claim: ready-when-returned -->
`container` returns a server that is initialized and unsealed: the first command a test sends is
answered, with no wait or retry in the test.

<!-- claim: host-url -->
`url` is `http://127.0.0.1:PORT`, where `PORT` is the host port Docker mapped to the container's
port 8200. An application on the host reaches Vault's HTTP API at `url` with `token`.

<!-- claim: token-option -->
`token` is the server's root token: `opts.token` when given, `prova-root` otherwise. The client
authenticates with the same token.

<!-- claim: image-options -->
The package runs the `hashicorp/vault` image. Without `opts.tag`, Docker pulls its `latest` tag;
`opts.tag` picks another.

Dev mode keeps everything in memory, and mounts the KV version 2 engine at `secret/`. Teardown is
Prova's: the container is tied to `ctx`, and `prova.containerized` removes it when the fixture's
scope ends.

## The client

The client runs the `vault` CLI inside the container, against the `secret/` mount, so it needs
nothing installed on the host.

<!-- claim: kv-round-trip -->
`client:kv_put(path, data)` writes the key-value pairs in `data` as the secret at `path`, and
`client:kv_get(path)` reads them back as a flat table. Values are strings: a number or boolean
written by `kv_put` reads back as its string spelling. Spaces, quotes and non-ASCII characters
survive the round trip.

<!-- claim: kv-overwrite -->
A second `kv_put` to the same path replaces the secret, and `kv_get` reads the latest version.

<!-- claim: kv-miss -->
`client:kv_get(path)` returns `nil` for a secret that doesn't exist.

`kv_get` returns `nil` when the CLI fails for any reason, not only for a missing secret. A test that
must tell a miss from an error uses `client:cli`.

<!-- claim: kv-list -->
`client:kv_list(path)` returns the names directly under `path`; a name that has entries below it ends
in `/`. Without `path`, it lists the mount's root. It returns `{}` when nothing is there.

<!-- claim: kv-delete -->
`client:kv_delete(path)` deletes the latest version of the secret at `path`, after which `kv_get`
returns `nil`. Deleting a secret that doesn't exist does nothing and doesn't raise.

<!-- claim: status -->
`client:status()` returns `vault status` as a table, with the fields `initialized`, `sealed` and
`version`.

<!-- claim: cli-escape-hatch -->
`client:cli(args, stdin)` runs any `vault` command, authenticated with the client's token, and
returns its standard output. `stdin`, when given, is the command's standard input. A command that
fails raises an error.
