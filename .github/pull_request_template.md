# Manual Pull Request

## 🚀 Summary

<!-- Describe what you've changed and why. Be concise but clear. -->

## 📦 Affected Areas

- [ ] Docker Compose stack
- [ ] Doco-CD config or bootstrap
- [ ] Ansible
- [ ] Secrets (Infisical, SOPS)
- [ ] Network (FRR / BGP, Traefik, dexd DNS)
- [ ] Backups
- [ ] CI
- [ ] Other: <!-- Specify -->

---

## ✅ Checklist

- [ ] No plaintext secrets are committed; local secrets are SOPS-encrypted
- [ ] New stack secrets exist in Infisical (`/<stack>/`, `prod`) and are mapped in `docker/nereus/.doco-cd.yaml`
- [ ] Images pinned to a version tag, with a digest where possible
- [ ] Traefik labels and `dexd.enabled` set for anything published
- [ ] Changes outside this repo (TrueNAS, UniFi, Cloudflare, Infisical) noted in `docs/setup.md`
- [ ] `mise run bootstrap -- --check` passes if Ansible or `.doco-cd/` changed
- [ ] CI workflows (if applicable) run successfully

---

## 🧠 Notes for Myself

<!-- Leave any reminders, notes, or follow-ups for future you here. -->
