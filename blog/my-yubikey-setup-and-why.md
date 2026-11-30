---
title: My YubiKey setup and why
description: what lives on each yubikey applet, how several keys share one identity, and why ssh goes through the openpgp card
date: 2026-11-30
tags: [yubikey, gpg, ssh, sops, nixos]
---

I use a YubiKey for four things: SSH, signing commits, decrypting the secrets
my NixOS machines deploy with, and sudo. I have more than one YubiKey, and any
of them does all four with the same keys. This post is how that is laid out and
why each part looks the way it does. The step-by-step commands are in the wiki,
linked at the end.

## what's on the key

A YubiKey is several independent applets on one device, each with its own keys
and its own PIN rules. I use four of them.

| applet      | what's on it                         | used for                                                          |
| ----------- | ------------------------------------ | ----------------------------------------------------------------- |
| OpenPGP     | subkeys `[S]` `[E]` `[A]`            | `[A]`: SSH login and commit signing. `[E]`: sops. `[S]`: not used |
| PIV         | P-256 key and certificate in slot 82 | age identity for sops, fallback path                              |
| FIDO2 / U2F | one `pam_u2f` credential per key     | sudo and login on NixOS                                           |
| OATH        | TOTP secrets                         | codes via `yubioath-flutter`                                      |

Pulling the key out also locks the screen: a udev rule on the `remove` event
runs `loginctl lock-sessions`.

## one identity on several keys

The point of a second YubiKey is that losing the first isn't a lockout. That
only works if the second one is the same identity. Otherwise every backup key
is another public key to add to every server, every forge, and every secrets
file. So the keys are generated off the card, backed up, and then imported onto
each YubiKey.

### openpgp: subkeys from an offline master

The GPG master key only certifies (`[C]`): it creates subkeys, extends their
expiry, and revokes them. It has no expiry and stays offline. The three subkeys
for signing, encryption and authentication expire after two years and are the
only part that goes onto the YubiKeys.

The order matters. `keytocard` moves a subkey to the card and removes the local
private copy on `save`. So the encrypted backup has to exist before the first
`keytocard`, and every further YubiKey is provisioned from that backup. Back up
afterwards and the second key fails with `unusable secret key`.

### piv: one age key in slot 82

`age-plugin-yubikey` normally generates a new key on each device, which means
one age recipient per YubiKey and every secret encrypted to all of them.
Instead, I generate a P-256 key once with `openssl`, write a self-signed
certificate the plugin recognizes, and import both into PIV slot 82 on every
YubiKey. They all report the same `age1yubikey1…` recipient.

The cost: that private key exists as a file during setup. It can be backed up,
and it can leak, until it's shredded.

### where the public halves go

My NixOS machines are managed with [clan](https://clan.lol), so the public keys
live as clan vars, `gpg-pubkey.asc` and `id_yubikey.pub`, shared to every
machine. Home Manager links `id_yubikey.pub` into `~/.ssh/` and imports the GPG
public key into the keyring. My sops user key lists exactly two recipients: one
`pgp` fingerprint and one `age1yubikey1…`.

## why ssh goes through the openpgp card

A YubiKey can hold an SSH key three ways: as a FIDO2 resident key, in a PIV
slot, or as the OpenPGP authentication subkey. I use the last one.

With FIDO2 resident keys, each YubiKey generates its own credential. Every
backup key is a different SSH public key, and each one has to be added to every
forge, every `authorized_keys`, and every allowed-signers file. More state, more
places to get it wrong.

PIV can hold the same imported key on every YubiKey. But on Linux it needs
OpenSC or PKCS#11, `yubikey-agent` doesn't fit, and it prompts for the PIN on
nearly every use, even with PIN policy `never`.

The OpenPGP authentication subkey can be imported onto every YubiKey, so there
is one stable SSH public key. And `gpg-agent` serves it as an SSH agent with a
PIN cache. The cache is what decided it.

|                           | openpgp auth key (chosen)             | fido2 resident key                    | piv key                                   |
| ------------------------- | ------------------------------------- | ------------------------------------- | ----------------------------------------- |
| same key on many YubiKeys | yes, import one auth subkey onto each | no, each key is a distinct credential | yes in theory, key material is importable |
| Linux SSH agent           | `gpg-agent` SSH support               | `ssh-agent`/`ssh-sk`, per-key         | OpenSC/PKCS#11; `yubikey-agent` no fit    |
| PIN prompts               | cached by `gpg-agent`                 | touch/PIN per policy                  | nearly every use                          |
| private key               | on the card                           | on the card                           | on the card                               |

### commits are signed with the ssh key

Git and jj sign with `gpg.format = ssh`, using the same authentication key,
instead of OpenPGP signatures. Forges already understand SSH signing keys, so
there is no GPG trust model to deal with. Local verification needs an
allowed-signers file. The `[S]` subkey is on the card but unused for commits.

## one pin, then cached

Everything that needs the card goes through `gpg-agent`, then `scdaemon`
(`disable-ccid = true`, so it shares the device through `pcscd` instead of
locking USB exclusively), to the card. The card still performs every signature
and every decryption; the keys never leave it. What `gpg-agent` caches is the
PIN, so I type it once and not on every `git commit`. SSH and commit signing use
the SSH cache:

```nix
# modules/home-manager/system/yubikey-gpg.nix
services.gpg-agent = {
  enableSshSupport = true;
  defaultCacheTtlSsh = 14400; # 4h
  maxCacheTtlSsh = 86400; # 24h
};
```

Everything else, including sops decryption, uses the GPG cache from `gpg.nix`:
`defaultCacheTtl` 24 hours, `maxCacheTtl` 7 days.

Secrets are where this pays off most. Every clan/sops secret is encrypted to
both recipients. The repo's `.envrc` sets the PGP fingerprint and leaves the age
command commented out, so sops decrypts through the PGP recipient, which means
through `gpg-agent`:

```bash
# .envrc
# export SOPS_AGE_KEY_CMD="age-plugin-yubikey --identity"
export SOPS_PGP_FP="<fingerprint>"
```

Deploying many machines in one run decrypts many secrets. On the PGP path the
PIN is asked at most once per cache window, instead of once per secret per
machine, which makes unattended clan deploys possible. The PIV/age path has no
agent and asks on every decrypt, so it stays in every secret file as a fallback
for machines where the GPG key isn't set up. The clan inventory loads
`age-plugin-yubikey` through `secrets.age.plugins` for that path.

## what I gave up

- **Touch is off, the cache is long.** No slot requires a touch. Once the PIN
  is in, an unlocked session with the key inserted can sign and authenticate
  without me until the cache expires. The security boundary is the unlocked
  session, not each operation. `ykman openpgp keys set-touch` or a shorter TTL
  would move it back if I stop trusting the session.
- **One key for login and signing.** SSH login and commit signing use the same
  authentication key. That is weaker separation than a dedicated signing key.
- **More moving parts.** `gpg-agent`, `scdaemon` and `pcscd` are more complex
  than a key file in `~/.ssh`. A file would be simpler and not hardware-backed.
- **The age key existed as a file.** Between `openssl` and `shred`, the PIV key
  was on disk.

## losing a key

The keys on the card are non-extractable. Malware on a host can't copy them; at
worst it can use them while the YubiKey is inserted and the PIN is cached. A
thief gets a device that is useless without the PIN, and the OpenPGP applet
blocks after three wrong attempts by default.

So a lost YubiKey isn't an emergency. Nothing is exposed in the meantime, and
the response is rotation: new subkeys from the offline master, a new PIV age key
and `sops updatekeys`, updated `authorized_keys`, forge keys, allowed-signers,
and `u2f_keys`, plus rotating any TOTP secrets that were on the card. That
invalidates the lost key everywhere it was trusted. A broken key is simpler:
restore the backup and provision a replacement with `keytocard`.

## sudo with a touch

The FIDO2/U2F applet handles local auth through `pam_u2f`. It is `sufficient`,
so a touch replaces the password, and without one PAM moves on to password or
fingerprint. U2F credentials are per device, so the enrollment mappings
(`pamu2fcfg` output) are a shared clan var that every machine reads.

The `origin` is set explicitly to `pam://yubikey`. Without `-o`, `pamu2fcfg`
uses `pam://<hostname>`, which ties an enrollment to one machine.

## open problem: phone access

Everything above assumes a NixOS machine running `pcscd` and `gpg-agent`. On a
phone, OATH and FIDO2 work over NFC or USB-C, but the SSH and sops setup stops
there, and I don't have a good answer for it yet.

## related

- [[gpg-ssh-and-git-signing-with-yubikey|gpg, ssh, and git signing with yubikey]]
- [[shared-age-identity-across-multiple-yubikeys|shared age identity across multiple yubikeys]]
- [[pam-u2f-origin-and-appid|pam u2f origin and appid]]
