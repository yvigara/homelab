# Homelab

Flux GitOps repository for a single-node k3s cluster. Flux applies whatever is on `main`, so merging a pull request is the deployment.

## Layout

- `kubernetes/clusters/lab/sed-lab-01`: Flux entry point. It loads `repos`, `crds`, `core` and `apps`.
- `kubernetes/apps/<namespace>/<app>/ks.yaml`: the Flux Kustomization. Manifests are in the `app/` directory next to it.
- `bootstrap/`: Terraform for Flux, Auth0 and Flatcar. Yann runs it.
- `images/`: Dockerfiles, built and pushed to GHCR by a workflow when they change on `main`.

Copy the structure of a neighbouring app when adding one, including the `yaml-language-server` schema comments.

## Rules

- Change the cluster only through Git. Use `kubectl` and `flux` to read and diagnose, never to apply, patch or delete.
- This repository is public. Never commit a plaintext secret. Use an `ExternalSecret` in the cluster and `fnox.toml` for Terraform.
- Renovate updates versions. Give a version it can't detect a `# renovate:` annotation.
- When Terraform adds a key to `flux-runtime-info` or `cluster-secrets`, add a fake value to `kubernetes/core/flux-system/konflate/app/render-stubs.yaml`.

## Tools

Tools are pinned in `mise.toml`. Run them with `mise x -- <tool>`. Add a tool there rather than installing it another way, then run `mise lock`.

`mise.toml` reads secrets that exist only on Yann's machine. Anywhere else, set `MISE_NO_ENV=1` or every `mise x` fails with "failed to parse template".

## Check a change

Render the manifests before pushing any change under `kubernetes/`:

```sh
awk '/^  [a-z-]+\.yaml: \|$/{print "---";p=1;next} p&&/^    /{print substr($0,5)}' \
  kubernetes/core/flux-system/konflate/app/render-stubs.yaml > "${TMPDIR:-/tmp}/stubs.yaml"
mise x -- flate test all -p kubernetes/clusters/lab/sed-lab-01 --supply "${TMPDIR:-/tmp}/stubs.yaml" --no-progress
```

- `flate test hr -n <namespace>` limits the check to one namespace. `flate diff` shows the rendered change.
- A "Forbidden" or "blocked by" result means a chart host is unreachable, not that the manifest is wrong. Say which apps weren't rendered.
- Run `mise x -- arbitre` after changing `.github/`, and `mise x -- shellcheck <file>` after changing a shell script.
- Konflate posts the rendered diff on each pull request.

## Git

- When the work is done and checked, commit, push the branch and open a draft pull request without asking. Yann reviews and merges.
- Work on a branch. Never push to `main`.
- To bring a branch up to date, merge `main` into it. Don't amend or rebase pushed commits, so that a force push is never needed.
- If the branch's pull request has already merged, start again from the latest `main` and open a new one.
- Run `git commit -m "..."` and `git push` as separate commands, with no `cd`, heredoc or other command chained to them. Chained forms stay in the local sandbox, where commit signing fails.
- There is no pull request template.
