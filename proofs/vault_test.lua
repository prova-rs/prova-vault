-- The prova-vault proof suite: each claim in docs/design/contract.md, proven against a real dev-mode
-- Vault container through the vault-CLI client, the way a consumer uses it. Requires docker; skips
-- otherwise.
--
-- Each proof names the claims it proves with `covers`, so `prova attest` can check that every claim
-- was proven and `prova specs backfill` that every proof is backed by a claim.

local vault = require("vault")
local C = "docs/design/contract.md#"
local DOCKER = { "docker" }

local default = prova.fixture("vault", Scope.File, function(ctx)
  return vault.container(ctx)
end)

-- A second container proving the options surface: a custom root token, end to end.
local custom = prova.fixture("vault-custom", Scope.File, function(ctx)
  return vault.container(ctx, { token = "acceptance-root" })
end)

prova.test("container returns a client, a url, a token and the container, unsealed and ready", {
  requires = DOCKER,
  covers = { C .. "provisions-a-resource", C .. "ready-when-returned", C .. "status" },
}, function(t)
  local v = t:use(default)
  t:expect(type(v.client)):equals("table")
  t:expect(type(v.url)):equals("string")
  t:expect(type(v.token)):equals("string")
  t:expect(v.container):never():is_nil()
  -- The first call after container() returns, with no wait or retry of our own.
  local s = v.client:status()
  t:expect(s.initialized):is_true()
  t:expect(s.sealed):is_false()
  t:expect(s.version):matches("^%d+%.%d+")
end)

prova.test("an app on the host reaches Vault's HTTP API at url with token", {
  requires = { "docker", "curl" },
  covers = { C .. "host-url" },
}, function(t)
  local v = t:use(default)
  local port = v.url:match("^http://127%.0%.0%.1:(%d+)$")
  t:expect(port, "url is http://127.0.0.1:PORT"):never():is_nil()
  t:expect(tonumber(port)):equals(tonumber(v.container:host_port(8200)))

  v.client:kv_put("app/reach", { probe = "from-the-host" })
  local res = shell.run({
    "curl", "-sf", "-H", "X-Vault-Token: " .. v.token, v.url .. "/v1/secret/data/app/reach",
  })
  t:expect(res:ok(), "curl reached Vault at url with token"):is_true()
  t:expect(json.decode(res.stdout).data.data.probe):equals("from-the-host")
  v.client:kv_delete("app/reach")
end)

prova.test("the token defaults to prova-root, and opts.token is honored end to end", {
  requires = DOCKER,
  covers = { C .. "token-option" },
}, function(t)
  local v = t:use(default)
  t:expect(v.token):equals("prova-root")
  t:expect(v.client:cli({ "token", "lookup", "-format=json" })):contains('"prova-root"')

  local c = t:use(custom)
  t:expect(c.token):equals("acceptance-root")
  -- The server's root token is the custom one, and the client authenticates with it.
  t:expect(c.client:cli({ "token", "lookup", "-format=json" })):contains('"acceptance-root"')
  c.client:kv_put("smoke/one", { ok = "yes" })
  t:expect(c.client:kv_get("smoke/one").ok):equals("yes")
end)

prova.test("opts.tag picks another hashicorp/vault tag", {
  requires = DOCKER,
  covers = { C .. "image-options" },
}, function(t)
  local pinned = vault.container(t, { tag = "1.17" })
  t:expect(pinned.client:status().version):matches("^1%.17%.")
  -- Without a tag, the version is whatever latest is: just a version, and not the pinned one's line.
  t:expect(t:use(default).client:status().version):matches("^%d+%.%d+%.%d+")
end)

prova.test("kv put and get round-trip strings, and numbers and booleans as strings", {
  requires = DOCKER,
  covers = { C .. "kv-round-trip" },
}, function(t)
  local c = t:use(default).client
  local tricky = 'pass "word" with spaces — unicode: ✓'
  c:kv_put("app/db", { username = "svc", password = tricky, port = 5432, tls = true })
  local secret = c:kv_get("app/db")
  t:expect(secret.username):equals("svc")
  t:expect(secret.password):equals(tricky)
  t:expect(secret.port):equals("5432")
  t:expect(secret.tls):equals("true")
  c:kv_delete("app/db")
end)

prova.test("an overwrite wins: the latest version is what reads back", {
  requires = DOCKER,
  covers = { C .. "kv-overwrite" },
}, function(t)
  local c = t:use(default).client
  c:kv_put("app/rotating", { key = "v1", old = "gone" })
  c:kv_put("app/rotating", { key = "v2" })
  local secret = c:kv_get("app/rotating")
  t:expect(secret.key):equals("v2")
  t:expect(secret.old):is_nil()
  c:kv_delete("app/rotating")
end)

prova.test("a missing secret reads as nil", {
  requires = DOCKER,
  covers = { C .. "kv-miss" },
}, function(t)
  t:expect(t:use(default).client:kv_get("nowhere/nothing")):is_nil()
end)

prova.test("kv_list lists one level, folders with a trailing slash, the root without a path", {
  requires = DOCKER,
  covers = { C .. "kv-list" },
}, function(t)
  local c = t:use(default).client
  c:kv_put("listing/a", { v = "1" })
  c:kv_put("listing/b", { v = "2" })
  c:kv_put("listing/sub/c", { v = "3" })

  local names = c:kv_list("listing")
  table.sort(names)
  t:expect(names):equals({ "a", "b", "sub/" })
  t:expect(c:kv_list()):contains("listing/")
  t:expect(c:kv_list("nowhere")):equals({})

  c:kv_delete("listing/a")
  c:kv_delete("listing/b")
  c:kv_delete("listing/sub/c")
end)

prova.test("kv_delete removes the secret, and deleting a miss is a no-op", {
  requires = DOCKER,
  covers = { C .. "kv-delete" },
}, function(t)
  local c = t:use(default).client
  c:kv_put("app/doomed", { v = "1" })
  c:kv_delete("app/doomed")
  t:expect(c:kv_get("app/doomed")):is_nil()
  local ok = pcall(function() c:kv_delete("nowhere/nothing") end)
  t:expect(ok, "deleting a miss does not raise"):is_true()
end)

prova.test("cli is the escape hatch: any command, stdin, and a failure raises", {
  requires = DOCKER,
  covers = { C .. "cli-escape-hatch" },
}, function(t)
  local c = t:use(default).client
  -- `-` reads the value from stdin.
  c:cli({ "kv", "put", "-mount=secret", "app/stdin", "value=-" }, "piped in")
  t:expect(c:kv_get("app/stdin").value):equals("piped in")
  t:expect(c:cli({ "kv", "get", "-mount=secret", "-field=value", "app/stdin" })):equals("piped in")
  local ok = pcall(function() c:cli({ "kv", "get", "-mount=secret", "nowhere/nothing" }) end)
  t:expect(ok, "a failing command raises"):is_false()
  c:kv_delete("app/stdin")
end)
