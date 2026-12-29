#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Richtet den Vermittlungsserver als Dienst ein oder entfernt ihn wieder. Ändert nichts an anderen Diensten, am Webserver
# oder an der Firewall.
#
#   sudo ./install.sh            einrichten oder erneuern
#   sudo ./install.sh entfernen  spurlos entfernen
set -euo pipefail
cd "$(dirname "$0")"

service=command2027-relay
program=/usr/local/bin/rts-relay
unit=/etc/systemd/system/$service.service
port=27027

[[ $EUID = 0 ]] || { echo "Bitte mit sudo aufrufen." >&2; exit 1; }
command -v systemctl >/dev/null || { echo "Dieses Skript braucht systemd." >&2; exit 1; }

case "${1:-}" in
    "") ;;
    entfernen)
        systemctl disable --now $service 2>/dev/null || true
        rm -f "$program" "$unit"
        systemctl daemon-reload
        echo "Entfernt. Eine Freigabe für Port $port in der Firewall bitte von Hand zurücknehmen."
        exit
        ;;
    *) echo "Aufruf: sudo ./install.sh [entfernen]" >&2; exit 2 ;;
esac

case "$(uname -m)" in
    x86_64) binary=rts-relay-x86_64 ;;
    aarch64) binary=rts-relay-aarch64 ;;
    *) echo "Für $(uname -m) ist kein Programm dabei." >&2; exit 1 ;;
esac

if ! systemctl is-active --quiet $service && ss -Hltn "sport = :$port" | grep -q .; then
    echo "Port $port ist schon belegt. Es wurde nichts verändert." >&2
    exit 1
fi

install -m 755 "$binary" "$program.neu"
mv "$program.neu" "$program"
install -m 644 $service.service "$unit"
systemctl daemon-reload
systemctl enable --quiet $service
systemctl restart $service
sleep 1
systemctl is-active --quiet $service || { journalctl -u $service -n 20 --no-pager; exit 1; }
echo "Läuft auf Port $port. Von außen erreichbar ist er, sobald die Firewall TCP $port durchlässt."
