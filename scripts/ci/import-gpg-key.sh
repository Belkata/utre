#!/usr/bin/env bash
# CI helper (release.yml): import the Utre repository signing key into a fresh GNUPGHOME and
# make it usable by makepkg, repo-add and gpg without a prompt. Run as the `builder` user.
#
# Reads two files that the workflow wrote with mode 600 and that this script deletes:
#   $HOME/gpg-key.asc   the ASCII-armoured secret key (secret UTRE_REPO_GPG_PRIVATE_KEY)
#   $HOME/gpg-pass      its passphrase, possibly empty (secret UTRE_REPO_GPG_PASSPHRASE)
# Key material is never printed. Fails unless the imported key has the expected fingerprint.
set -euo pipefail
umask 077

want="${UTRE_REPO_GPGKEY:-8D9A9E543BB6D88237D174A78BE15C9843ADD341}"
keyfile="$HOME/gpg-key.asc"
passfile="$HOME/gpg-pass"
export GNUPGHOME="${GNUPGHOME:-$HOME/.gnupg}"
trap 'rm -f "$keyfile" "$passfile"' EXIT

mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"
{
  echo "allow-loopback-pinentry"
  echo "allow-preset-passphrase"
  echo "default-cache-ttl 7200"
  echo "max-cache-ttl 7200"
} > "$GNUPGHOME/gpg-agent.conf"
echo "pinentry-mode loopback" > "$GNUPGHOME/gpg.conf"
gpgconf --kill gpg-agent 2>/dev/null || true

[ -s "$keyfile" ] || { echo "::error::no key file; is UTRE_REPO_GPG_PRIVATE_KEY set?"; exit 1; }
gpg --batch --quiet --pinentry-mode loopback --passphrase-file "$passfile" --import "$keyfile" >/dev/null 2>&1 \
  || { echo "::error::could not import the repository key (wrong armour, or a wrong passphrase)"; exit 1; }

fpr="$(gpg --batch --with-colons --list-secret-keys "$want" 2>/dev/null | sed -n 's/^fpr:::::::::\([0-9A-F]*\):$/\1/p' | head -n1)"
[ "$fpr" = "$want" ] || { echo "::error::the imported key is not $want"; exit 1; }

# Cache the passphrase for every secret (sub)key so makepkg and repo-add never prompt.
preset="$(gpgconf --list-dirs libexecdir)/gpg-preset-passphrase"
if [ -s "$passfile" ]; then
  gpg --batch --with-colons --with-keygrip --list-secret-keys "$want" \
    | sed -n 's/^grp:::::::::\([0-9A-F]*\):$/\1/p' \
    | while read -r grip; do
        "$preset" --preset --passphrase "$(cat "$passfile")" "$grip"
      done
fi

# Prove it can sign without a prompt.
echo test | gpg --batch --local-user "$want" --clearsign >/dev/null 2>&1 \
  || { echo "::error::the repository key cannot sign (passphrase?)"; exit 1; }
echo "repository key $want imported and able to sign"
