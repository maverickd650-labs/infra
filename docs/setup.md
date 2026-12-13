# Setup outside this repo

Everything nereus needs that isn't in git. Work top to bottom on a fresh install.
Menu names are for TrueNAS SCALE 25.x and UniFi Network 9.x and may differ
slightly on other versions.

## 1. Infisical Cloud (eu.infisical.com)

Create one project (its ID is `INFISICAL_PROJECT_ID`) with a `prod` environment
and these folders and secrets:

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

Create two **machine identities** using Universal Auth:

- **ansible**: read access to `/doco-cd`. Its client ID and secret go in your
  shell as `INFISICAL_CLIENT_ID` and `INFISICAL_CLIENT_SECRET`.
- **doco-cd**: read access to `/traefik`, `/dexd` and `/infisical`. Its client
  ID and secret go in the `/doco-cd` folder, as above.

If these values still live in 1Password, copy them across. The repo no longer
reads `op://` references.

> Keep a copy of `ENCRYPTION_KEY` and `AUTH_SECRET` somewhere safe outside
> Infisical. Without them the self-hosted instance's data can't be decrypted.

## 2. TrueNAS (nereus)

- **Apps**: Apps → Configure → Choose Pool, so the Docker daemon runs.
- **SSH**: System → Services → SSH on. Credentials → Users → `truenas_admin`:
  add your Mac's public key, and allow sudo without a password (Ansible uses
  `become`). The playbook checks that sshd prefers post-quantum key exchange
  (`mlkem768x25519-sha256` or `sntrup761x25519-sha512`).
- **Web UI ports**: Traefik needs 80 and 443. Either move the UI under
  System → General Settings → GUI (for example to 81 and 444), or bind the UI to
  the NAS's own address only, so 192.168.30.5 is free.
- **Traefik address**: add `192.168.30.5/32` as an alias on the NAS's LAN
  interface (Network → Interfaces → edit → Aliases), then Test and Save. Docker
  can't publish ports on an address the host doesn't have. FRR announces this
  /32 to the gateway, so it can sit outside any VLAN's subnet.
- **Doco-CD port**: 8880/tcp must be reachable from GitHub if you use the
  webhook. Otherwise polling every hour is enough.

## 3. UniFi

### BGP peer for FRR

`00-frr` peers from nereus (AS 64515, router ID 192.168.50.118) to the gateway
at 192.168.1.1 (AS 64513). It announces `192.168.30.5/32`.

On the gateway: Settings → Routing → BGP → Create, select the gateway, and
upload an FRR config like this:

```
router bgp 64513
 bgp router-id 192.168.1.1
 no bgp ebgp-requires-policy
 neighbor 192.168.50.118 remote-as 64515
 neighbor 192.168.50.118 ebgp-multihop 2
 !
 address-family ipv4 unicast
  neighbor 192.168.50.118 activate
 exit-address-family
```

> 192.168.1.1 and 192.168.50.118 are in different subnets. eBGP only allows one
> hop by default, so either peer with the gateway's own address on the
> 192.168.50.x network, or add `ebgp-multihop 2` on **both** sides (that
> includes `docker/nereus/00-frr/config/frr.conf`).

If you use zone-based firewall rules, allow TCP 179 between the gateway and
nereus.

Check it: `docker exec frr vtysh -c 'show bgp summary'` on nereus should show
the session as Established, and the gateway's routing table should list
192.168.30.5/32.

### API key for dexd

Settings → Control Plane → Integrations → Create API Key. Store it in Infisical
as `/dexd/UNIFI_API_KEY`. dexd writes local DNS records (A records pointing to
192.168.30.5, plus TXT ownership records) and never touches records it didn't
create.

## 4. Cloudflare

Create an API token with **Zone → DNS → Edit** on `maverickd650.dev`. Store it
in Infisical as `/traefik/CF_DNS_API_TOKEN`. Traefik uses it for the DNS-01
challenge to get the `*.maverickd650.dev` wildcard certificate. No public DNS
records are needed for internal services.

## 5. GitHub (optional webhook)

Doco-CD polls `main` hourly. For instant deploys, go to repo Settings → Webhooks
→ Add webhook:

- Payload URL: `http://<nereus>:8880/v1/webhook`
- Content type: `application/json`
- Secret: the `/doco-cd/WEBHOOK_SECRET` value
- Events: just the push event

GitHub must be able to reach that URL, so this needs a port forward or tunnel.
If you don't want to expose it, stick with polling.

## First deploy order

`03-infisical` joins the `apps` network that `02-traefik` creates. If Doco-CD
tries Infisical first on a fresh host, it fails once and then succeeds on the
next run.
