# infra

Non-Kubernetes homelab infrastructure. Today that's **nereus**, a TrueNAS SCALE
box running Docker Compose stacks that [Doco-CD](https://github.com/kimdre/doco-cd)
deploys straight from this repo.

## How it works

```
GitHub (main) ──poll hourly / webhook──▶ Doco-CD on nereus ──▶ docker/nereus/<NN-stack>/
                                              │
                                              └──secrets──▶ Infisical Cloud (eu.infisical.com)
```

1. Ansible bootstraps Doco-CD on TrueNAS once (`ansible/nereus/playbook.yaml`).
2. Doco-CD polls `main`, reads `docker/nereus/.doco-cd.yaml`, and auto-discovers
   every sub-directory of `docker/nereus/` that holds a `docker-compose.yaml`.
   Each one becomes its own Compose project. Deleting a directory removes the stack.
3. Secrets are pulled from **Infisical Cloud** at deploy time and injected as
   Compose variables. Nothing secret is committed.

Doco-CD deliberately uses Infisical Cloud, not the self-hosted Infisical in
`03-infisical`, so it never depends on something it deploys itself. The
self-hosted instance is for the cluster.

## Layout

| Path | What it is |
|------|------------|
| `ansible/nereus/playbook.yaml` | Bootstraps Doco-CD on TrueNAS and checks SSH uses post-quantum key exchange |
| `ansible/nereus/inventory.yaml` | Inventory for nereus |
| `ansible/requirements.yaml` | Ansible collections (installed by mise) |
| `docker/nereus/.doco-cd.yaml` | Doco-CD deploy config shared by every stack, including the secret map |
| `docker/nereus/.doco-cd/docker-compose.app.yaml` | Doco-CD itself (not managed by Doco-CD) |
| `docker/nereus/00-frr` | FRR: announces Traefik's address 192.168.30.5/32 to the UniFi gateway over BGP |
| `docker/nereus/01-dexd` | dexd: creates UniFi local DNS records for Traefik-routed containers |
| `docker/nereus/02-traefik` | Traefik: TLS for `*.maverickd650.dev` via Cloudflare DNS-01, post-quantum TLS 1.3 |
| `docker/nereus/03-infisical` | Self-hosted Infisical for the cluster, behind Traefik, with nightly `pg_dump` backups to a pool dataset |
| `docs/setup.md` | Everything to set up outside this repo: Infisical, TrueNAS, UniFi, Cloudflare, GitHub |

## Bootstrap

Do the one-off setup in [docs/setup.md](docs/setup.md) first.

[mise](https://mise.jdx.dev) installs everything the Mac needs. That's
Ansible (with `ansible-core` and the `infisicalsdk` package the Infisical
collection imports), the Infisical CLI, sops, age, uv, and the collections in
`ansible/requirements.yaml`.

Ansible's Infisical machine identity lives in `.env.sops.yaml`, encrypted with
sops and the same age key as `home-operations`. mise decrypts it whenever it
loads this directory, so the credentials are never stored in plain text.

```sh
cp ~/GitHub/home-operations/age.key .     # git-ignored; mise needs it to load
mise install                              # tools + collections
mise run secrets                          # replace the three replace-me values
mise run bootstrap -- --check             # dry run
mise run bootstrap                        # deploy Doco-CD to nereus
```

`mise install` also sets up the same lefthook pre-commit hooks as
`home-operations`: oxfmt formatting, shellcheck, zizmor on workflows, a check
that every `*.sops.*` file is really encrypted, and `mise lock` whenever
`.mise/config.toml` changes.

Without `age.key`, every mise command in this repo fails, because the
encrypted file can't be decrypted. mise also points the Infisical CLI at
`eu.infisical.com`, so `infisical login` and `infisical secrets` work straight
away. Nothing else needs installing on TrueNAS.

## Adding a stack

1. Create `docker/nereus/NN-name/docker-compose.yaml`.
2. Put any secrets in Infisical under `/name/` in the `prod` environment.
   Then map them in `external_secrets` in `docker/nereus/.doco-cd.yaml`.
3. To publish through Traefik, join the external `apps` network and add
   `traefik.enable`, a `Host()` router rule and `dexd.enabled: "true"`.
   dexd then creates the DNS record. See `03-infisical` for an example.
4. Merge to `main`. Doco-CD picks it up within the hour, or straight away if
   the webhook is set up.

Pin images to a version tag, with a digest where you can.

## Updates

Renovate keeps images, mise tools and Ansible collections up to date, using the
same `home-operations` presets and shared label and auto-merge rules as
`home-operations`. Patch, minor and digest bumps auto-merge, except that 0.x
images only auto-merge patches. Doco-CD, FRR and Traefik minors, and every
major, wait for review. Postgres and Redis majors are switched off because they
need a data migration. Doco-CD updates only take effect after
`mise run bootstrap`.
