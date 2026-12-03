# prova-vault

A HashiCorp Vault package for [Prova](https://github.com/prova-rs/prova): an ephemeral **dev-mode
Vault** (in-memory, unsealed, root token known) provisioned per suite, driven over the `vault`
CLI already in the image — zero native code. Seed secrets, point the app under test at the URL +
token, assert what it wrote.

```lua
local vault = require("vault")

local v = prova.fixture("vault", Scope.File, function(ctx)
  return vault.container(ctx)                 -- { client, url, token, container }
end)

prova.test("the app reads its database credentials from vault", { requires = { "docker" } },
  function(t)
  local secrets = t:use(v)
  secrets.client:kv_put("app/db", { username = "svc", password = "hunter2" })
  -- boot the app with VAULT_ADDR = secrets.url, VAULT_TOKEN = secrets.token …
  t:expect(secrets.client:kv_get("app/db").password):equals("hunter2")
end)
```

## Install

```bash
prova packages add vault       # pins [dependencies] vault = { git = …, tag = "…" }
```

or pin it manually in `prova.toml` (prova 0.30 or later):

```toml
[dependencies]
vault = { git = "https://github.com/prova-rs/prova-vault", tag = "v1.0" }
```

## API

`vault.container(ctx, opts?)` → `{ client, url, token, container }` — `opts.token` sets the dev
root token (default `"prova-root"`); `opts.tag`/`opts.timeout` override the image tag (default
`latest`) and
readiness budget.

The client wraps KV v2 at the dev-mode `secret/` mount:

| verb | behavior |
|---|---|
| `kv_put(path, data)` | write scalar `k=v`s; keys sorted for deterministic argv |
| `kv_get(path)` | flat table of strings, or `nil` on a miss |
| `kv_list(path?)` | entries directly under the prefix; `{}` when none |
| `kv_delete(path)` | latest version; idempotent |
| `status()` | parsed `vault status` (initialized/sealed/version) |
| `cli(args, stdin?)` | the escape hatch: any vault CLI argv, raw stdout |

Values are scalars (string/number/boolean) — the CLI `k=v` form. Nested secrets: store a JSON
string and decode on read.

## Design

The package's contract lives in [`docs/design/contract.md`](docs/design/contract.md), declared as
Prova's spec source in `prova.toml`. Each normative statement there carries a `<!-- claim: id -->`
anchor, and each proof in `proofs/` names the claims it proves with `covers`. CI fails if a claim
has no passing proof, or a proof has no claim.

## Develop

```bash
prova                        # run proofs/ against ./init.lua (needs Docker)
prova package lint init.lua  # check the namespacing grammar
prova attest                 # every claim proven by a proof that passed in the last run
prova specs backfill         # every proof backed by a claim
```

Every test gates on `requires = { "docker" }`, so a machine without a daemon skips rather than
fails. When you change the API, update the contract first, then the proof that covers the claim,
then the code.

MIT licensed.
