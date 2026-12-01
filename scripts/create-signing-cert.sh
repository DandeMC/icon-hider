#!/bin/bash
# Legt ein lokales, selbst erstelltes Zertifikat an, mit dem build.sh Icon Hider signiert.
#
# Wozu: Mit gleichbleibender Signatur behält macOS die Freigabe für die
# Bedienungshilfen auch nach neuen Builds. Eine Ad-hoc-Signatur ändert sich bei
# jedem Build, und macOS vergisst die Freigabe dann jedes Mal.
#
# - Gilt nur auf diesem Mac und nur zum Signieren eigener Programme.
# - Kein Apple-Konto und keine Internetverbindung nötig.
# - Der private Schlüssel liegt im Anmelde-Schlüsselbund; nur codesign darf ihn benutzen.
# - Entfernen:  scripts/create-signing-cert.sh --remove
#   (oder Schlüsselbundverwaltung › Anmeldung › Meine Zertifikate › „Icon Hider Local Signing“ löschen)
set -euo pipefail

NAME="Icon Hider Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
OPENSSL=/usr/bin/openssl   # Apples LibreSSL: erzeugt PKCS#12, das der Schlüsselbund lesen kann

if [[ "${1:-}" == "--remove" ]]; then
  if security delete-identity -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "Zertifikat „$NAME“ entfernt."
  else
    echo "Kein Zertifikat „$NAME“ gefunden."
  fi
  exit 0
fi

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "Das Zertifikat „$NAME“ ist schon vorhanden."
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.cnf" <<EOF
[ req ]
distinguished_name = dn
x509_extensions = codesign
prompt = no

[ dn ]
CN = $NAME

[ codesign ]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

echo "==> Erzeuge Schlüssel und Zertifikat (10 Jahre gültig)"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

# Einmal-Passwort nur für die Übergabedatei; sie wird gleich danach gelöscht.
TRANSFER="$("$OPENSSL" rand -hex 16)"
"$OPENSSL" pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -passout "pass:$TRANSFER" -out "$WORK/identity.p12"

if [[ "${1:-}" == "--dry-run" ]]; then
  echo "==> Probelauf: Zertifikat erzeugt, aber NICHT in den Schlüsselbund gelegt."
  "$OPENSSL" x509 -in "$WORK/cert.pem" -noout -subject -enddate -ext extendedKeyUsage 2>/dev/null \
    || "$OPENSSL" x509 -in "$WORK/cert.pem" -noout -subject -enddate
  "$OPENSSL" pkcs12 -in "$WORK/identity.p12" -passin "pass:$TRANSFER" -noout && echo "PKCS#12-Datei lesbar."
  exit 0
fi

echo "==> Lege es im Anmelde-Schlüsselbund ab (nur codesign darf den Schlüssel benutzen)"
security import "$WORK/identity.p12" -k "$KEYCHAIN" -f pkcs12 -P "$TRANSFER" -T /usr/bin/codesign >/dev/null

if security find-identity -p codesigning "$KEYCHAIN" | grep -q "\"$NAME\""; then
  echo "==> Fertig. build.sh signiert ab jetzt damit."
else
  echo "==> Achtung: Das Zertifikat ist im Schlüsselbund, wird aber nicht als Signatur-Identität erkannt." >&2
  exit 1
fi
