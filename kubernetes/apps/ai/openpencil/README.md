# openpencil

[OpenPencil Cloud](https://github.com/open-pencil/open-pencil) at
`https://openpencil.${DOMAIN}`: a design editor, its API and an MCP endpoint,
served by one process. Upstream docs are in `packages/docs/cloud`.

| Piece | Where it comes from |
| --- | --- |
| Server | `app/`, image `ghcr.io/open-pencil/cloud` |
| Postgres | Shared CNPG cluster; `database/cnpg/postgres/db-openpencil.yaml` |
| Object store | RustFS bucket `openpencil-files`, with a user limited to it |
| Storage route | `storage/rustfs/app/httproute-openpencil.yaml` |

## Access

The hostname is public and has no Cloudflare Access policy, because MCP clients
sign in with OpenPencil's own OAuth. What protects it:

- Sign-in is with GitHub, and a new account does nothing until an administrator
  approves it.
- The editor needs a sign-in, and guests can't open shared links.
- The object store is reachable only under `/openpencil-files`, and only with a
  signed request.

## Before the first deployment

1. Create a GitHub App for sign-in, with the account permission **Email
   addresses: read-only** and the callback URL
   `https://openpencil.${DOMAIN}/api/auth/callback/github`.
2. Add its client ID and secret to Bitwarden as `OPENPENCIL_GITHUB_CLIENT_ID`
   and `OPENPENCIL_GITHUB_CLIENT_SECRET`.
3. Apply `bootstrap/fluxcd`. It creates `OPENPENCIL_PG_PASSWORD`,
   `OPENPENCIL_AUTH_SECRET` and `OPENPENCIL_S3_SECRET_KEY`.

## First administrator

Sign in once with GitHub, approve the account, sign in again, then grant the
role:

```sh
kubectl -n ai exec deploy/openpencil -c app -- node server.mjs admin approve <email>
kubectl -n ai exec deploy/openpencil -c app -- node server.mjs admin grant <email>
```

## Connect an agent

```sh
claude mcp add --transport http openpencil https://openpencil.${DOMAIN}/mcp
```

In claude.ai, add the same address as a custom connector. Document tools work at
any time. **Design tools need the document open in a browser tab.**

## Limits

- Files are capped at 95 MB, under Cloudflare's 100 MB request limit.
- GitHub, Google, Apple and email are the only sign-in methods. Dex isn't
  supported.
