---
title: Moving my NixOS secrets out of git
description: why I dropped sops-nix across six machines and moved to secret-bunker-iroh without giving up clan or offline boots
date: 2026-12-08
tags: [nixos, clan, secrets, homelab]
---

You can't "store now, decrypt later" ciphertext that was never published in the
first place. Until today, my public NixOS repo held 237 encrypted `sops-nix`
secret files. I had already patched `clan-cli` to generate post-quantum `age`
keys (`mlkem768x25519`), which helps, but not putting encrypted secrets in a
public git history at all is the cleaner answer.

Today I moved all six machines off `sops-nix` onto
[Mic92's fork of secret-bunker-iroh](https://github.com/Mic92/secret-bunker-iroh)
(currently tracking its `systemd` branch rather than upstream) and deleted
`sops/` from the repo.

## the problem with secrets in git

Putting encrypted secrets in git (`sops-nix`, `agenix`) is the default in the
NixOS world because it fits the "everything in one repo" mental model. It works,
until it doesn't:

- **Public history is forever.** Even well-encrypted secrets sit on GitHub
  indefinitely, waiting for future cryptanalysis or a leaked key.
- **Revoking a host is painful.** If a laptop goes missing, you have to
  re-encrypt every shared secret file in git and redeploy every other machine.
- **Git noise on every change.** Every new service, rotation, or re-keyed host
  fills the commit log with ciphertext blobs and `sops/` symlink trees.
- **Workstation key plumbing.** Managing secrets from a headless dev host meant
  carrying custom `clan-cli` patches, `age-plugin-yubikey`, `phonetpm`, and
  `gpg` just to decrypt files during deploys.

## why secret-bunker-iroh is the sweet spot

`secret-bunker-iroh` is a small Rust server that holds secrets in an encrypted
SQLite database and talks to machines over iroh (peer-to-peer QUIC with
post-quantum key exchange, direct LAN addresses, and relay fallback).

Compared to heavyweight vaults like OpenBao or HashiCorp Vault, there is no
unseal ceremony, no token dance, and no cluster to babysit. It is one binary on
my home server (`nixbox`), and it solves the exact problems git-based secrets
create:

- **Zero secrets in git.** Only public `vars/` (SSH public keys, Yggdrasil IPs,
  TLS certs, machine IDs) stay in the repo, so CI can evaluate and build every
  host without ever touching the bunker.
- **Offline boots still work.** Every host runs `bunker-creds`, which mirrors
  only its own authorized secrets into an encrypted local `mirror.sqlite`. If
  `nixbox` is down or my laptop boots on a train with no network, every service
  still starts from the local mirror and resyncs when `nixbox` is reachable
  again.
- **Real revocation in one line.** Each admin workstation (`desktop`, `laptop`,
  `nixworker`) gets its own local `client.key` instead of sharing one key.
  Removing a machine from `adminMachines` in Nix automatically revokes it in
  `nixbox` and rotates every affected group's encryption key on the next `clan`
  run.
- **No need to drop clan.** Rather than rewriting my fleet around a new
  deployment tool, I wired `secret-bunker-iroh` in as a native
  `clan.vars.settings.secretStore = "secret-bunker"` backend. Every service
  module keeps its existing `clan.core.vars.generators.*` declarations unchanged.

## what happens if a disk dies

A central secret server only feels safe if recovery is boring:

- **A workstation dies:** reinstall, run `clan machines update <host>` from any
  other admin machine, and it gets a fresh `client.key` automatically.
- **Any other machine dies:** reinstall with `clan machines install`, and
  `bunker-creds` pulls all of its secrets back from `nixbox`.
- **`nixbox` itself dies:** the other five machines keep running from their
  local `mirror.sqlite` caches. Reinstall `nixbox` with `server.key` from Proton
  Pass, restore `bunker.sqlite` from the nightly Borg backup (snapshotted via
  SQLite `VACUUM INTO` without the online operational key), and run
  `secret-bunker-iroh recover` with `backup.age` from Proton Pass.

## the result

All six machines (`nixbox`, `nixworker`, `desktop`, `laptop`, `gateway`, and an
ARM `ha-green`) now run on `secret-bunker-iroh`. Deleting `sops/` removed 237
encrypted secret files, the `sops-nix` flake input, and two `clan-cli` patches
from the repo. Only 74 public files remain in `vars/`.

If you want the wiring details and tradeoffs, the full decision doc is in
[nixfiles](https://github.com/fosskar/nixfiles/blob/main/docs/decisions/secret-management.md).
