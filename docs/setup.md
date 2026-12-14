# Setup outside this repo

Everything nereus needs that isn't in git. Work top to bottom on a fresh install.
Menu names are for TrueNAS SCALE 25.x and UniFi Network 9.x and may differ
slightly on other versions.

## 1. Infisical Cloud (eu.infisical.com)

Create one project with a `prod` environment. Link this repo to it with
`infisical init` (see the README), which commits its ID in `.infisical.yaml`. Add
these folders and secrets:

| Folder | Secret | Used by |
|--------|--------|---------|
| `/doco-cd` | `INFISICAL_CLIENT_ID` | Doco-CD's own machine identity (client ID) |
| `/doco-cd` | `INFISICAL_CLIENT_SECRET` | Doco-CD's own machine identity (client secret) |
| `/doco-cd` | `API_KEY` | Doco-CD REST API key, any long random string |
| `/doco-cd` | `WEBHOOK_SECRET` | GitHub webhook secret, any long random string |
| `/traefik` | `CF_DNS_API_TOKEN` | Cloudflare token (see section 4) |
| `/dexd` | `UNIFI_API_KEY` | UniFi API key (see section 3) |
| `/infisical` | `ENCRYPTION_KEY` | `openssl rand -hex 16` |
| `/infisical` | `AUTH_SECRET` | `openssl rand -base64 32` |
| `/infisical` | `POSTGRES_PASSWORD` | `openssl rand -hex 24` |

Create one **machine identity** using Universal Auth:

- **doco-cd**: read access to `/traefik`, `/dexd` and `/infisical`. Its client
  ID and secret go in the `/doco-cd` folder, as above.

Ansible needs no identity of its own. `mise run bootstrap` uses your own
`infisical login` session, so your user needs read access to `/doco-cd`.
If you made an **ansible** machine identity earlier, delete it.

> Keep a copy of `ENCRYPTION_KEY` and `AUTH_SECRET` somewhere safe outside
> Infisical. Without them the self-hosted instance's data can't be decrypted.

## 2. TrueNAS (nereus)

- **Apps**: Apps → Configure → Choose Pool, so the Docker daemon runs.
- **SSH**: System → Services → SSH on. Credentials → Users → `truenas_admin`:
  add your Mac's public key, and allow sudo without a password (Ansible uses
  `become`). The playbook writes Doco-CD's files to
  `~truenas_admin/.config/doco-cd`, so the user needs a home directory. It also
  checks that sshd prefers post-quantum key exchange (`mlkem768x25519-sha256`
  or `sntrup761x25519-sha512`).
- **Web UI ports**: Traefik needs 80 and 443. Either move the UI under
  System → General Settings → GUI (for example to 81 and 444), or bind the UI to
  the NAS's own address only, so 192.168.30.5 is free.
- **Traefik VIP**: nereus itself is 192.168.50.118 on `br0`. Add
  `192.168.30.5/32` as an alias on `br0` (Network → Interfaces → br0 → edit →
  Aliases), then Test and Save. Docker
  can't publish ports on an address the host doesn't have. FRR announces this
  /32 to the gateway.
- **Infisical backups**: dumps go to `/mnt/Backups/Backups/infisical` (the
  `Backups` dataset on the `Backups` pool). Create it first as a child dataset
  (Generic preset) owned by `truenas_admin:truenas_admin` with mode `700`,
  because the backup container won't start without it. The container runs as
  root, so it can always write there; `truenas_admin` can read the dumps.
  It writes a `pg_dump` there on start and every 24 hours, keeping
  14 days. Make sure Data Protection → Periodic Snapshot Tasks covers the
  `Backups` dataset, and add a Cloud Sync or Replication task if you want a copy
  off the NAS.
- **Doco-CD port**: 8880/tcp must be reachable from GitHub if you use the
  webhook. Otherwise polling every hour is enough.

## 3. UniFi

### BGP peer for FRR

`00-frr` peers from nereus (AS 64515, router ID 192.168.50.118) to the gateway
at 192.168.1.1 (AS 64513). It announces only `192.168.30.5/32` and accepts
nothing back, so routes from the gateway never reach TrueNAS's routing table.

The gateway already runs `router bgp 64513` for the Kubernetes cluster, and
UniFi takes one BGP config per gateway. So **edit the existing config**
(Settings → Routing → BGP → your gateway's config) rather than creating a new
one. Add the `nereus` peer-group next to `k8s`, and the prefix-list after the
`router bgp` block:

```
router bgp 64513
  bgp router-id 192.168.1.1
  no bgp ebgp-requires-policy

  neighbor k8s peer-group
  neighbor k8s remote-as 64514
  neighbor 192.168.50.51 peer-group k8s

  neighbor nereus peer-group
  neighbor nereus remote-as 64515
  neighbor 192.168.50.118 peer-group nereus

  address-family ipv4 unicast
    neighbor k8s next-hop-self
    neighbor k8s soft-reconfiguration inbound
    neighbor nereus soft-reconfiguration inbound
    neighbor nereus prefix-list NEREUS-IN in
  exit-address-family
exit
!
ip prefix-list NEREUS-IN seq 10 permit 192.168.30.5/32
```

> nereus peers with 192.168.1.1 from 192.168.50.118, the same way Cilium does
> from 192.168.50.51. nereus opens the session, and FRR needs
> `ebgp-multihop 2` because 192.168.1.1 isn't on its subnet. The gateway side
> needs no multihop, because 192.168.50.118 is directly connected to it.

`192.168.30.0/24` is its own UniFi network, like the cluster's
`192.168.20.0/24` pool. Keep devices off it: anything on that network would
look for 192.168.30.5 on its own segment instead of following the BGP route.

If you use zone-based firewall rules, allow TCP 179 from nereus to the gateway
(a policy into the Gateway zone). BGP needs a gateway and firmware that support
it; your cluster already peers, so this one does.

Check it: `docker exec frr vtysh -c 'show bgp summary'` on nereus should show
the session as Established, and the gateway's routing table should list
192.168.30.5/32.

### API key for dexd

Settings → Control Plane → Integrations → Create API Key. Store it in Infisical
as `/dexd/UNIFI_API_KEY`. dexd writes local DNS records (A records pointing to
192.168.30.5, plus TXT ownership records) and never touches records it didn't
create.

## 4. Cloudflare

Create an API token with **Zone → Zone → Read** and **Zone → DNS → Edit** on
`maverickd650.dev`. Traefik needs both: it reads the zone to find its ID, then
edits the DNS records. Store it in Infisical as `/traefik/CF_DNS_API_TOKEN`.
Traefik uses it for the DNS-01 challenge to get the `*.maverickd650.dev` wildcard certificate. No public DNS
records are needed for internal services.

## 5. GitHub

The repo lives at
[`MaverickD650-labs/infra`](https://github.com/MaverickD650-labs/infra) and is
public, so Doco-CD clones it without a token. If you ever make it private,
create a fine-grained token (resource owner `MaverickD650-labs`, this repo
only, Contents: Read), store it in Infisical as `/doco-cd/GIT_ACCESS_TOKEN`,
and pass it to Doco-CD as `GIT_ACCESS_TOKEN`.

Renovate runs from the Mend Renovate GitHub App, which must be installed on
the `MaverickD650-labs` organisation with access to this repo.

### Optional webhook

Doco-CD polls `main` hourly. For instant deploys, go to repo Settings → Webhooks
→ Add webhook:

- Payload URL: `http://<public address>/v1/webhook`, forwarded to `192.168.50.118:8880`
- Content type: `application/json`
- Secret: the `/doco-cd/WEBHOOK_SECRET` value
- Events: just the push event

GitHub must be able to reach that URL, so this needs a port forward or tunnel.
If you don't want to expose it, stick with polling.

## First deploy order

`03-infisical` joins the `apps` network that `02-traefik` creates.
`03-infisical/.doco-cd.yaml` sets `depends_on: [02-traefik]`, so Doco-CD
deploys Traefik first.

## Restoring Infisical

Dumps are in `/mnt/Backups/Backups/infisical` on nereus, one per day. A restore
also needs the same `ENCRYPTION_KEY` and `AUTH_SECRET` from Infisical Cloud.

```sh
docker stop infisical-backend
docker exec -i infisical-db pg_restore --clean --if-exists \
  -U infisical -d infisical < /mnt/Backups/Backups/infisical/infisical-YYYYMMDD-HHMMSS.dump
docker start infisical-backend
```

## Upgrading Postgres to a new major version

A new major version can't read the old data directory, so each major gets its
own volume (`pg_data_18`, then `pg_data_19`), filled from a dump before the
image bump is merged. The old volume is left alone, so going back is a revert.
These steps run on nereus as `truenas_admin`; replace `18` for later majors.

1. Stop writes and take a final dump on the old version. The name doesn't
   match the nightly pattern, so the 14-day cleanup leaves it alone.

   ```sh
   docker stop infisical-backend
   docker exec infisical-backup sh -c \
     'pg_dump --format=custom --file=/backups/pre-pg18-upgrade.dump && pg_restore --list /backups/pre-pg18-upgrade.dump >/dev/null && echo ok'
   ```

2. Create the new volume under the stack's Compose project and restore into it
   with a throwaway container on the new version:

   ```sh
   project=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' infisical-db)
   docker volume create --label com.docker.compose.project="$project" \
     --label com.docker.compose.volume=pg_data_18 "${project}_pg_data_18"
   docker run -d --name pg-upgrade -e POSTGRES_USER=infisical -e POSTGRES_DB=infisical \
     -e POSTGRES_PASSWORD="$(docker exec infisical-db printenv POSTGRES_PASSWORD)" \
     -v "${project}_pg_data_18:/var/lib/postgresql" postgres:18-alpine
   until docker exec pg-upgrade pg_isready -q -h 127.0.0.1 -U infisical; do sleep 2; done
   docker exec -i pg-upgrade pg_restore --exit-on-error --no-owner -U infisical -d infisical \
     < /mnt/Backups/Backups/infisical/pre-pg18-upgrade.dump
   docker exec pg-upgrade psql -U infisical -d infisical -c 'ANALYZE'
   docker stop pg-upgrade && docker rm pg-upgrade
   ```

   `pg_isready` checks TCP on purpose: during first-time init the image runs a
   socket-only server, so a socket check can pass before init has finished.

3. Merge the change that bumps both `postgres` images and mounts
   `pg_data_18:/var/lib/postgresql` (from 18 the image expects the volume
   there, not at `/var/lib/postgresql/data`). Doco-CD recreates the stack on
   the filled volume and starts the backend again.
4. Log in to the UI, and check the backend logs. Remove the old volume after a
   week or so (`docker volume ls | grep pg_data`, then `docker volume rm`),
   drop it from `volumes:`, and delete `pre-pg18-upgrade.dump`.

To roll back before step 4, revert the merge. The old volume still holds
everything up to step 1.
