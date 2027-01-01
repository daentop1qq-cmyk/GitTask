#!/usr/bin/env bash
# Подготовка личного VPN-сервера (Ubuntu 24.04 / Debian 12, KVM VPS).
#
# Что делает:
#   - apt update, базовые пакеты (curl, ufw, fail2ban, обновления безопасности)
#   - swap 2 ГБ, если RAM <= 2 ГБ и swap нет
#   - BBR (tcp congestion control) + сетевые тюнинги sysctl
#   - UFW: разрешить SSH_PORT (по умолчанию 22), 443/tcp (VLESS REALITY),
#     443/udp (Hysteria2); опционально 80/tcp для ACME HTTP-челленджа
#   - fail2ban для sshd, unattended-upgrades
#
# Что НЕ делает (сознательно):
#   - не ставит панель и не генерирует секреты — это следующий шаг,
#     см. docs/panel-and-inbounds.md
#   - не открывает порт панели в интернет (панель — только по SSH-туннелю)
#
# Запуск:  sudo SSH_PORT=22 bash server/prepare.sh
#          sudo OPEN_HTTP_FOR_ACME=1 bash server/prepare.sh   # если Hysteria2 по ACME с доменом

set -euo pipefail

SSH_PORT="${SSH_PORT:-22}"
OPEN_HTTP_FOR_ACME="${OPEN_HTTP_FOR_ACME:-0}"

if [[ $EUID -ne 0 ]]; then
  echo "Запусти от root: sudo $0" >&2
  exit 1
fi

# shellcheck disable=SC1091
source /etc/os-release || true
case "${ID:-}" in
  ubuntu|debian) ;;
  *)
    case "${ID_LIKE:-}" in
      *debian*) ;;
      *) echo "Скрипт рассчитан на Ubuntu/Debian, у тебя: ${ID:-unknown}. Прерываю." >&2; exit 1 ;;
    esac
    ;;
esac

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl gnupg git ufw fail2ban openssl
# unattended-upgrades есть не во всех новых релизах — не валим весь деплой из-за него
apt-get install -y unattended-upgrades || echo "ПРЕДУПРЕЖДЕНИЕ: unattended-upgrades недоступен в этом релизе, обновления — вручную." >&2

# --- swap 2 ГБ на маленьких тарифах (панель + Xray на 2 ГБ RAM) ---
TOTAL_MEM_KB="$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
if ! swapon --show 2>/dev/null | grep -q . && [[ "${TOTAL_MEM_KB:-0}" -le 2097152 && ! -f /swapfile-vpn ]]; then
  echo "Создаю swap 2 ГБ..."
  fallocate -l 2G /swapfile-vpn
  chmod 600 /swapfile-vpn
  mkswap /swapfile-vpn >/dev/null
  swapon /swapfile-vpn
  grep -q '/swapfile-vpn' /etc/fstab 2>/dev/null || echo '/swapfile-vpn none swap sw 0 0' >> /etc/fstab
fi

# --- BBR + тюнинг сети ---
modprobe tcp_bbr 2>/dev/null || true
cat > /etc/sysctl.d/99-vpn-tuning.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.core.somaxconn=4096
net.ipv4.tcp_max_syn_backlog=4096
net.core.rmem_max=26214400
net.core.wmem_max=26214400
net.ipv4.tcp_rmem=4096 87380 26214400
net.ipv4.tcp_wmem=4096 65536 26214400
EOF
sysctl --system >/dev/null 2>&1 || true
if ! grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
  echo "ПРЕДУПРЕЖДЕНИЕ: модуль bbr недоступен в ядре, останется cubic." >&2
fi

# --- firewall: сначала SSH, потом enable (важно не отрезать себя) ---
ufw allow "${SSH_PORT}/tcp" comment 'SSH'
ufw allow 443/tcp comment 'VLESS REALITY'
ufw allow 443/udp comment 'Hysteria2'
if [[ "$OPEN_HTTP_FOR_ACME" == "1" ]]; then
  ufw allow 80/tcp comment 'ACME HTTP challenge'
fi
ufw default deny incoming
ufw default allow outgoing
ufw --force enable

# --- fail2ban: sshd ---
mkdir -p /etc/fail2ban/jail.d
cat > /etc/fail2ban/jail.d/sshd-vpn.local <<EOF
[sshd]
enabled = true
port = ${SSH_PORT}
maxretry = 5
findtime = 10m
bantime = 1h
EOF
systemctl enable --now fail2ban 2>/dev/null || true

# --- автообновления безопасности ---
dpkg-reconfigure -f noninteractive unattended-upgrades >/dev/null 2>&1 || true
systemctl enable --now unattended-upgrades 2>/dev/null || true

cat <<EOF

Готово. Порты: ${SSH_PORT}/tcp (SSH), 443/tcp (VLESS REALITY), 443/udp (Hysteria2)$([[ "$OPEN_HTTP_FOR_ACME" == "1" ]] && echo ', 80/tcp (ACME)').

Дальше (docs/panel-and-inbounds.md):
  1) Панель 3X-UI (официальный установщик):
     bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh)
     Порт панели в ufw НЕ открываем! Доступ — по SSH-туннелю:
       ssh -L <PANEL_PORT>:127.0.0.1:<PANEL_PORT> root@<SERVER_IP>
       затем открыть http://localhost:<PANEL_PORT>/<PANEL_PATH>/
  2) Hysteria2 (официальный установщик, конфиг — server/hysteria2/config.example.yaml):
     bash <(curl -Ls https://raw.githubusercontent.com/apernet/hysteria/master/scripts/install_server.sh)
EOF
