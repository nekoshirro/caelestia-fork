#!/usr/bin/env bash
# ==============================================================================
# Caelestia Shell & Custom System Installer
# Repository: https://github.com/nekoshirro/caelestia-fork.git
# Author: Hafidz Muzakky <ais.muzakky@gmail.com>
# ==============================================================================

set -euo pipefail

# Colors & Logging
BOLD="\033[1m"
GREEN="\033[1;32m"
BLUE="\033[1;34m"
YELLOW="\033[1;33m"
RED="\033[1;31m"
CYAN="\033[1;36m"
RESET="\033[0m"

log() { echo -e "${BLUE}[*]${RESET} $1"; }
ok()  { echo -e "${GREEN}[✓]${RESET} $1"; }
warn(){ echo -e "${YELLOW}[!]${RESET} $1"; }
err() { echo -e "${RED}[✗]${RESET} $1"; exit 1; }
banner() {
    echo -e "${CYAN}${BOLD}"
    echo "====================================================================="
    echo "       Caelestia Shell & Full Environment Automated Installer       "
    echo "====================================================================="
    echo -e "${RESET}"
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMP_SWAP_CREATED=false

cleanup() {
    if [ "$TEMP_SWAP_CREATED" = true ] && [ -f /swapfile_temp ]; then
        log "Cleaning up temporary 8GB build swap..."
        sudo swapoff /swapfile_temp 2>/dev/null || true
        sudo rm -f /swapfile_temp || true
        ok "Temporary swap removed."
    fi
}
trap cleanup EXIT INT TERM

# ------------------------------------------------------------------------------
# 1. Environment & Privilege Checks
# ------------------------------------------------------------------------------
banner

if [ "$(id -u)" -eq 0 ]; then
    err "Please do NOT run this script directly as root or with sudo!\nRun it as your normal user: ./install.sh\nThe script will request sudo when required."
fi

if [ ! -f /etc/arch-release ]; then
    err "This installer is designed specifically for Arch Linux."
fi

log "Authenticating sudo credentials..."
sudo -v
# Keep sudo alive in background
while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &
SUDO_PID=$!
trap 'kill "$SUDO_PID" 2>/dev/null || true; cleanup' EXIT INT TERM

# ------------------------------------------------------------------------------
# 2. Performance Tuning & Anti-OOM Swap
# ------------------------------------------------------------------------------
log "Checking memory & configuring anti-OOM compile protections..."
TOTAL_SWAP_KB=$(grep SwapTotal /proc/meminfo | awk '{print $2}')
AVAIL_ROOT_GB=$(df -BG --output=avail / | tail -1 | tr -dc '0-9')
if [ "$TOTAL_SWAP_KB" -lt 8000000 ] && [ "${AVAIL_ROOT_GB:-0}" -ge 12 ]; then
    log "Available swap is under 8GB. Creating 8GB temporary high-speed swap for compile safety..."
    if swapon --show=NAME --noheadings | grep -qx "/swapfile_temp"; then
        sudo swapoff /swapfile_temp 2>/dev/null || true
    fi
    sudo rm -f /swapfile_temp
    sudo fallocate -l 8G /swapfile_temp || sudo dd if=/dev/zero of=/swapfile_temp bs=1M count=8192 status=progress
    sudo chmod 600 /swapfile_temp
    sudo mkswap /swapfile_temp >/dev/null
    sudo swapon -p 32767 /swapfile_temp
    sudo sysctl -q -w vm.swappiness=100 vm.watermark_scale_factor=125 vm.page-cluster=0
    TEMP_SWAP_CREATED=true
    ok "Activated 8GB temporary swap (priority 32767, swappiness=100)."
else
    ok "Sufficient swap or constrained disk (${TOTAL_SWAP_KB} kB swap, ${AVAIL_ROOT_GB:-0}G free)."
fi

export MAKEFLAGS="-j$(nproc)"
export CARGO_BUILD_JOBS="$(nproc)"
ok "Configured build jobs to maximum CPU threads: -j$(nproc)"

# ------------------------------------------------------------------------------
# 3. Base Prerequisites & AUR Helper Detection
# ------------------------------------------------------------------------------
log "Updating pacman keyring and installing base build prerequisites..."
sudo pacman -Sy --needed --noconfirm archlinux-keyring
sudo pacman -S --needed --noconfirm base-devel git curl wget

AUR_HELPER=""
if command -v paru >/dev/null 2>&1; then
    AUR_HELPER="paru"
elif command -v yay >/dev/null 2>&1; then
    AUR_HELPER="yay"
else
    log "Neither paru nor yay found. Attempting to bootstrap paru-bin from AUR..."
    BUILD_DIR=$(mktemp -d)
    if git clone https://aur.archlinux.org/paru-bin.git "$BUILD_DIR/paru-bin"; then
        if (cd "$BUILD_DIR/paru-bin" && makepkg -si --noconfirm); then
            AUR_HELPER="paru"
            ok "Installed paru successfully."
        fi
    fi
    rm -rf "$BUILD_DIR"

    # Fallback to yay-bin if paru-bin fails
    if [ -z "$AUR_HELPER" ]; then
        log "paru-bin bootstrap failed. Attempting yay-bin as fallback..."
        BUILD_DIR=$(mktemp -d)
        if git clone https://aur.archlinux.org/yay-bin.git "$BUILD_DIR/yay-bin"; then
            if (cd "$BUILD_DIR/yay-bin" && makepkg -si --noconfirm); then
                AUR_HELPER="yay"
                ok "Installed yay successfully."
            fi
        fi
        rm -rf "$BUILD_DIR"
    fi

    if [ -z "$AUR_HELPER" ]; then
        err "Failed to install an AUR helper (paru/yay). Please check internet connection."
    fi
fi
ok "Using AUR helper: $AUR_HELPER"

# ------------------------------------------------------------------------------
# 4. Native Pacman Packages Installation
# ------------------------------------------------------------------------------
# Ensure [multilib] repository is enabled for lib32-* GPU/Vulkan packages
if [ -f /etc/pacman.conf ] && ! grep -q '^\[multilib\]' /etc/pacman.conf; then
    log "Enabling [multilib] repository in /etc/pacman.conf..."
    sudo sed -i '/^#\[multilib\]/{s/^#//;n;s/^#//}' /etc/pacman.conf
    sudo pacman -Sy --noconfirm || true
fi

log "Installing official native pacman packages..."
NATIVE_PKGS_FILE="$SCRIPT_DIR/custom/packages/packages-native.txt"
if [ -f "$NATIVE_PKGS_FILE" ]; then
    mapfile -t NATIVE_PKGS < <(grep -v -E '^\s*#|^\s*$' "$NATIVE_PKGS_FILE")
    if ! sudo pacman -S --needed --noconfirm "${NATIVE_PKGS[@]}"; then
        warn "Batch native package install encountered errors. Retrying individually..."
        for pkg in "${NATIVE_PKGS[@]}"; do
            if ! pacman -Qi "$pkg" >/dev/null 2>&1; then
                sudo pacman -S --needed --noconfirm "$pkg" || warn "Failed to install native package: $pkg"
            fi
        done
    fi
    ok "Native packages installed successfully."
else
    warn "packages-native.txt not found, skipping."
fi

# ------------------------------------------------------------------------------
# 5. AUR Packages Installation (Third-Party Apps & Theming)
# ------------------------------------------------------------------------------
log "Installing AUR packages (Caelestia dependencies, Antigravity, ZapFast, Brave, Chrome, Filee, etc.)..."
AUR_PKGS_FILE="$SCRIPT_DIR/custom/packages/packages-aur.txt"
if [ -f "$AUR_PKGS_FILE" ]; then
    mapfile -t AUR_PKGS < <(grep -v -E '^\s*#|^\s*$' "$AUR_PKGS_FILE")
    
    # Try batch installation first for speed
    if ! $AUR_HELPER -S --needed --noconfirm "${AUR_PKGS[@]}"; then
        warn "Batch installation encountered errors. Retrying packages individually with resilient fallback..."
        for pkg in "${AUR_PKGS[@]}"; do
            if ! pacman -Qi "$pkg" >/dev/null 2>&1; then
                log "Installing: $pkg..."
                if ! $AUR_HELPER -S --needed --noconfirm "$pkg"; then
                    warn "Warning: Failed to install $pkg from AUR. Continuing installation..."
                fi
            fi
        done
    fi
    ok "AUR packages processing completed."
else
    warn "packages-aur.txt not found, skipping."
fi

# ------------------------------------------------------------------------------
# 6. Flatpak Setup & Applications Installation
# ------------------------------------------------------------------------------
log "Configuring Flatpak remotes and applications..."
if command -v flatpak >/dev/null 2>&1; then
    sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/ || true
    flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/ || true

    FLATPAK_PKGS_FILE="$SCRIPT_DIR/custom/packages/packages-flatpak.txt"
    if [ -f "$FLATPAK_PKGS_FILE" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            [[ "$line" =~ ^[[:space:]]*# ]] && continue
            [[ -z "${line// }" ]] && continue
            if [[ "$line" =~ ^APP:([^:]+):?(system|user)?$ ]]; then
                app_id="${BASH_REMATCH[1]}"
                install_type="${BASH_REMATCH[2]:-system}"
                log "Installing Flatpak app ($install_type): $app_id..."
                if [ "$install_type" = "system" ]; then
                    sudo flatpak install -y flathub "$app_id" || true
                else
                    flatpak install --user -y flathub "$app_id" || true
                fi
            fi
        done < "$FLATPAK_PKGS_FILE"
    fi

    # Deploy Flatpak overrides for fonts & sandbox permissions
    if [ -d "$SCRIPT_DIR/custom/configs/flatpak-overrides" ]; then
        log "Deploying Flatpak permissions & font access overrides..."
        mkdir -p "$HOME/.local/share/flatpak/overrides"
        cp -f "$SCRIPT_DIR/custom/configs/flatpak-overrides/"* "$HOME/.local/share/flatpak/overrides/"
        ok "Flatpak overrides deployed."
    fi
fi

# ------------------------------------------------------------------------------
# 7. System-Wide Configurations
# ------------------------------------------------------------------------------
log "Deploying system-level configuration files..."

# TCP ROCCET / ROCCET v2 DKMS Kernel Module (built before sysctl so roccet_v2 activates cleanly)
if [ -d "$SCRIPT_DIR/custom/kernel/tcp-roccet" ]; then
    log "Building and installing TCP ROCCET v2 DKMS module..."
    if ! command -v dkms >/dev/null 2>&1; then
        sudo pacman -S --needed --noconfirm dkms || warn "Failed to install dkms; skipping tcp-roccet DKMS build."
    fi
    if command -v dkms >/dev/null 2>&1 && [ -d "/usr/lib/modules/$(uname -r)/build" ]; then
        sudo dkms remove -m tcp-roccet -v 2.0 --all >/dev/null 2>&1 || true
        sudo rm -rf /usr/src/tcp-roccet-2.0
        sudo mkdir -p /usr/src/tcp-roccet-2.0
        sudo cp -f "$SCRIPT_DIR/custom/kernel/tcp-roccet/"* /usr/src/tcp-roccet-2.0/
        if sudo dkms add -m tcp-roccet -v 2.0 && sudo dkms build -m tcp-roccet -v 2.0 && sudo dkms install -m tcp-roccet -v 2.0; then
            ok "TCP ROCCET v2 DKMS module built and installed."
        else
            warn "TCP ROCCET v2 DKMS build failed; continuing with kernel default TCP CC."
        fi
    else
        warn "Kernel headers or dkms missing for $(uname -r); skipping tcp-roccet DKMS build."
    fi
fi

# Boot-time kernel modules (load bbr3 + roccet_v2 alongside built-in cubic/reno)
if [ -d "$SCRIPT_DIR/custom/configs/modules-load.d" ]; then
    sudo mkdir -p /etc/modules-load.d
    sudo cp -f "$SCRIPT_DIR/custom/configs/modules-load.d/"*.conf /etc/modules-load.d/
    sudo modprobe tcp_bbr3 2>/dev/null || true
    sudo modprobe tcp_roccet_v2 2>/dev/null || true
    ok "Deployed /etc/modules-load.d/*.conf."
fi

# Sysctl Configurations (Swap Tuning, Network MTU Probing, TCP ROCCET v2 + fq)
if [ -d "$SCRIPT_DIR/custom/configs/sysctl.d" ]; then
    sudo cp -f "$SCRIPT_DIR/custom/configs/sysctl.d/"*.conf /etc/sysctl.d/
    sudo sysctl --system >/dev/null 2>&1 || true
    ok "Deployed /etc/sysctl.d/*.conf."
fi

# Modprobe Configurations (NVIDIA DRM KMS, AMD PWM backlight fix)
if [ -d "$SCRIPT_DIR/custom/configs/modprobe.d" ]; then
    sudo mkdir -p /etc/modprobe.d
    sudo cp -f "$SCRIPT_DIR/custom/configs/modprobe.d/"*.conf /etc/modprobe.d/
    ok "Deployed /etc/modprobe.d/*.conf."
fi

# Ensure amdgpu.backlight=0 is present in UKI kernel cmdline so early-KMS amdgpu always uses PWM
if [ -f /etc/kernel/cmdline ] && ! grep -qw 'amdgpu.backlight=0' /etc/kernel/cmdline; then
    sudo sed -i 's/[[:space:]]*$/ amdgpu.backlight=0/' /etc/kernel/cmdline
    if command -v mkinitcpio >/dev/null 2>&1; then
        log "Rebuilding initramfs/UKI with amdgpu.backlight=0..."
        sudo mkinitcpio -P || warn "mkinitcpio -P failed; rebuild initramfs manually."
    fi
    ok "Configured amdgpu.backlight=0 in /etc/kernel/cmdline."
fi

# Environment Variables (VA-API Radeon, Firefox Sandbox, Filee Gestures)
if [ -f "$SCRIPT_DIR/custom/configs/environment/environment" ]; then
    sudo cp -f "$SCRIPT_DIR/custom/configs/environment/environment" /etc/environment
    ok "Deployed /etc/environment."
fi

# Faillock: prevent lockouts
if [ -f /etc/security/faillock.conf ]; then
    if grep -q "^# deny = 3" /etc/security/faillock.conf; then
        sudo sed -i 's/^# deny = 3/deny = 0/' /etc/security/faillock.conf
    elif ! grep -q "^deny = 0" /etc/security/faillock.conf; then
        echo "deny = 0" | sudo tee -a /etc/security/faillock.conf >/dev/null
    fi
    ok "Configured PAM faillock deny = 0."
fi

# Makepkg: full CPU threads
if [ -f /etc/makepkg.conf ]; then
    if grep -q "^#MAKEFLAGS=" /etc/makepkg.conf; then
        sudo sed -i 's/^#MAKEFLAGS=.*/MAKEFLAGS="-j$(nproc)"/' /etc/makepkg.conf
    elif ! grep -q "^MAKEFLAGS=" /etc/makepkg.conf; then
        echo 'MAKEFLAGS="-j$(nproc)"' | sudo tee -a /etc/makepkg.conf >/dev/null
    fi
    ok "Configured /etc/makepkg.conf MAKEFLAGS to all threads."
fi

# GDM Autologin & Hyprland Session
TARGET_USER="${SUDO_USER:-$USER}"
log "Configuring GDM automatic login to Hyprland for $TARGET_USER..."
sudo mkdir -p /etc/gdm /var/lib/AccountsService/users
cat << EOF | sudo tee /etc/gdm/custom.conf >/dev/null
# GDM configuration storage
[daemon]
AutomaticLoginEnable=True
AutomaticLogin=$TARGET_USER

[security]

[debug]
EOF

cat << EOF | sudo tee "/var/lib/AccountsService/users/$TARGET_USER" >/dev/null
[User]
Session=hyprland
SystemAccount=false
EOF
sudo chmod 600 "/var/lib/AccountsService/users/$TARGET_USER" 2>/dev/null || true
ok "Configured GDM autologin for $TARGET_USER."

# Virtual Consoles NumLock & ZRAM Generator Config
if [ -f "$SCRIPT_DIR/custom/configs/systemd/zram-generator.conf" ]; then
    sudo cp -f "$SCRIPT_DIR/custom/configs/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf
    ok "Deployed /etc/systemd/zram-generator.conf."
fi
if [ -f "$SCRIPT_DIR/custom/configs/systemd/numlock-vconsole.service" ]; then
    sudo cp -f "$SCRIPT_DIR/custom/configs/systemd/numlock-vconsole.service" /etc/systemd/system/
    sudo systemctl daemon-reload 2>/dev/null || true
    sudo systemctl enable numlock-vconsole.service 2>/dev/null || true
    ok "Deployed & enabled numlock-vconsole.service."
fi

# Enable core system services (all quick toggle backends & laptop hardware active at boot)
sudo systemctl enable gdm.service power-profiles-daemon NetworkManager bluetooth cups.service ufw.service legionaura.service fstrim.timer systemd-timesyncd.service 2>/dev/null || true
sudo systemctl unmask geoclue.service 2>/dev/null || true
sudo systemctl enable --now warp-svc.service 2>/dev/null || true
ok "Core system daemons enabled (gdm, power-profiles-daemon, NetworkManager, bluetooth, cups, ufw, legionaura, fstrim, warp-svc, geoclue)."

# Keep ProtonVPN daemon manual on boot
sudo systemctl disable proton.VPN.service 2>/dev/null || true

# Network & DNS Optimization (Upstream Cloudflare/Google DNS fallback & IPv4 Precedence)
log "Configuring network optimizations & upstream DNS fallback..."
sudo mkdir -p /etc/systemd/resolved.conf.d
cat <<'EOF' | sudo tee /etc/systemd/resolved.conf.d/dns_servers.conf >/dev/null
[Resolve]
DNS=1.1.1.1#cloudflare-dns.com 8.8.8.8#dns.google 2606:4700:4700::1111#cloudflare-dns.com 2001:4860:4860::8888#dns.google
FallbackDNS=1.0.0.1 8.8.4.4
DNSOverTLS=opportunistic
EOF
sudo systemctl enable --now systemd-resolved.service 2>/dev/null || true
sudo systemctl restart systemd-resolved.service 2>/dev/null || true
sudo ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
ok "Enabled systemd-resolved (stub mode) with upstream DNS fallback."

# Prefer IPv4 over IPv6 in glibc resolver (prevents native apps/CLI from hanging on unrouted or dropped IPv6 under VPN)
if [ -f /etc/gai.conf ]; then
    sudo sed -i 's/^#precedence ::ffff:0:0\/96  100/precedence ::ffff:0:0\/96  100/' /etc/gai.conf
elif [ -f /usr/share/doc/glibc/gai.conf ]; then
    sudo cp /usr/share/doc/glibc/gai.conf /etc/gai.conf
    sudo sed -i 's/^#precedence ::ffff:0:0\/96  100/precedence ::ffff:0:0\/96  100/' /etc/gai.conf
fi
ok "Configured IPv4 precedence in /etc/gai.conf."

# Memory & Anti-Freeze Protection (Full-RAM zram, disable heavy coredumps, systemd-oomd)
log "Configuring zram, coredump limits, and systemd-oomd anti-freeze protections..."
cat <<'EOF' | sudo tee /etc/systemd/zram-generator.conf >/dev/null
[zram0]
zram-size = ram
compression-algorithm = zstd
EOF
sudo mkdir -p /etc/systemd/coredump.conf.d
cat <<'EOF' | sudo tee /etc/systemd/coredump.conf.d/disable.conf >/dev/null
[Coredump]
Storage=none
ProcessSizeMax=0
EOF
sudo mkdir -p /etc/systemd/system/user-.slice.d
cat <<'EOF' | sudo tee /etc/systemd/system/user-.slice.d/50-oomd.conf >/dev/null
[Slice]
ManagedOOMSwap=kill
ManagedOOMMemoryPressure=kill
ManagedOOMMemoryPressureLimit=80%
EOF
sudo systemctl daemon-reload 2>/dev/null || true
sudo systemctl restart systemd-zram-setup@zram0.service 2>/dev/null || true
sudo systemctl enable --now systemd-oomd.service 2>/dev/null || true
ok "Configured full-RAM zram, disabled coredump storage, and enabled systemd-oomd."

# Sudo NOPASSWD configuration
TARGET_USER="${SUDO_USER:-$USER}"
log "Configuring passwordless sudo (NOPASSWD) for $TARGET_USER..."
SUDOERS_FILE="/etc/sudoers.d/99-nopasswd-$TARGET_USER"
echo "$TARGET_USER ALL=(ALL:ALL) NOPASSWD: ALL" | sudo tee "$SUDOERS_FILE" >/dev/null
sudo chmod 440 "$SUDOERS_FILE"
if sudo visudo -cf "$SUDOERS_FILE" >/dev/null 2>&1; then
    ok "Configured passwordless sudo for $TARGET_USER."
else
    warn "Syntax issue with sudoers file, reverting..."
    sudo rm -f "$SUDOERS_FILE"
fi

# Secure Boot Management
if command -v sbctl >/dev/null 2>&1; then
    log "Checking Secure Boot configuration (sbctl)..."
    # Auto-enroll keys if UEFI is currently in Setup Mode
    if sudo sbctl status 2>/dev/null | grep -q "Setup Mode:.*Enabled"; then
        log "UEFI is in Setup Mode. Creating and enrolling Secure Boot keys (with Microsoft vendor keys)..."
        sudo sbctl create-keys 2>/dev/null || true
        sudo sbctl enroll-keys -m 2>/dev/null || true
    fi

    # Auto-detect and sign EFI binaries and kernel
    for efi_dir in /boot/efi/EFI /boot/EFI /efi/EFI; do
        if [ -d "$efi_dir" ]; then
            find "$efi_dir" -type f \( -name "*.efi" -o -name "*.EFI" \) 2>/dev/null | while read -r efi_file; do
                sudo sbctl sign -s "$efi_file" 2>/dev/null || true
            done
        fi
    done

    for kern in /boot/vmlinuz-*; do
        if [ -f "$kern" ]; then
            sudo sbctl sign -s "$kern" 2>/dev/null || true
        fi
    done

    if sudo sbctl verify >/dev/null 2>&1; then
        ok "Secure Boot: EFI images and kernel signed and tracked by sbctl."
    else
        log "Secure Boot: Completed sbctl check."
    fi
fi

# ------------------------------------------------------------------------------
# 8. Custom Binaries, Scripts & Pacman Hooks
# ------------------------------------------------------------------------------
log "Deploying system scripts and pacman maintenance hooks..."

sudo mkdir -p /usr/local/bin /usr/local/share/caelestia-livewall/qml-patches /usr/local/share/caelestia-fan/icons /etc/pacman.d/hooks

# Scripts to /usr/local/bin
for bin in caelestia-livewall caelestia-livewall-optimizer caelestia-hotspot caelestia-display caelestia-fan caelestia-theme-auto gnome-control-center patch-caelestia-customizations.sh sanitize-gnome-keyring configure-browser-defaults.py zapfast warp-cli; do
    if [ -f "$SCRIPT_DIR/custom/bin/$bin" ]; then
        sudo cp -f "$SCRIPT_DIR/custom/bin/$bin" "/usr/local/bin/$bin"
        sudo chmod 755 "/usr/local/bin/$bin"
    fi
done

# Fan mode notification icons
if [ -d "$SCRIPT_DIR/custom/icons/fan" ]; then
    sudo cp -f "$SCRIPT_DIR/custom/icons/fan/"*.svg /usr/local/share/caelestia-fan/icons/
fi

# Symlinks
sudo ln -sf /usr/local/bin/caelestia-livewall /usr/local/bin/livewall
sudo ln -sf /usr/local/bin/caelestia-hotspot /usr/local/bin/hotspot
sudo ln -sf /usr/local/bin/caelestia-display /usr/local/bin/display
sudo ln -sf /usr/local/bin/caelestia-display /usr/local/bin/projector
sudo ln -sf /usr/local/bin/caelestia-fan /usr/local/bin/fan
sudo ln -sf /usr/local/bin/caelestia-theme-auto /usr/local/bin/theme-auto

# Wi-Fi Hotspot setup and sudoers permissions
if [ -f "/etc/conf.d/wireless-regdom" ]; then
    sudo sed -i 's/^#WIRELESS_REGDOM="ID"/WIRELESS_REGDOM="ID"/' /etc/conf.d/wireless-regdom 2>/dev/null || true
fi
if [ ! -f "/etc/sudoers.d/99-caelestia-hotspot" ]; then
    echo "ALL ALL=(ALL) NOPASSWD: /usr/local/bin/caelestia-hotspot, /usr/bin/create_ap" | sudo tee /etc/sudoers.d/99-caelestia-hotspot >/dev/null
    sudo chmod 440 /etc/sudoers.d/99-caelestia-hotspot
fi
if [ -x "/usr/local/bin/caelestia-hotspot" ]; then
    /usr/local/bin/caelestia-hotspot setup || true
fi

# Pacman hook
if [ -f "$SCRIPT_DIR/custom/hooks/99-caelestia-customizations.hook" ]; then
    sudo cp -f "$SCRIPT_DIR/custom/hooks/99-caelestia-customizations.hook" /etc/pacman.d/hooks/
fi

# Browser policies (disable background mode across all profiles)
if [ -d "$SCRIPT_DIR/custom/configs/policies/managed" ]; then
    sudo mkdir -p /etc/brave/policies/managed /etc/chromium/policies/managed /etc/opt/chrome/policies/managed
    sudo cp -f "$SCRIPT_DIR/custom/configs/policies/managed/"*.json /etc/brave/policies/managed/ 2>/dev/null || true
    sudo cp -f "$SCRIPT_DIR/custom/configs/policies/managed/"*.json /etc/chromium/policies/managed/ 2>/dev/null || true
    sudo cp -f "$SCRIPT_DIR/custom/configs/policies/managed/"*.json /etc/opt/chrome/policies/managed/ 2>/dev/null || true
fi

# QML patches backup in /usr/local/share/caelestia-livewall/qml-patches
if [ -d "$SCRIPT_DIR/custom/qml-patches" ]; then
    sudo cp -rf "$SCRIPT_DIR/custom/qml-patches/"* /usr/local/share/caelestia-livewall/qml-patches/
fi

# CaelestiaFox native messaging host (Firefox theme integration)
if [ -d "$SCRIPT_DIR/custom/firefox" ]; then
    sudo mkdir -p /usr/lib/caelestia /usr/lib/mozilla/native-messaging-hosts
    if [ -f "$SCRIPT_DIR/custom/firefox/caelestiafox" ]; then
        sudo cp -f "$SCRIPT_DIR/custom/firefox/caelestiafox" /usr/lib/caelestia/caelestiafox
        sudo chmod 755 /usr/lib/caelestia/caelestiafox
    fi
    if [ -f "$SCRIPT_DIR/custom/firefox/caelestiafox.json" ]; then
        sudo cp -f "$SCRIPT_DIR/custom/firefox/caelestiafox.json" /usr/lib/mozilla/native-messaging-hosts/caelestiafox.json
    fi
fi
ok "System binaries, hook, and QML patch repository installed."

# ------------------------------------------------------------------------------
# 9. User Scripts & Dotfiles Deployment
# ------------------------------------------------------------------------------
log "Deploying user dotfiles and configuration directories..."

mkdir -p "$HOME/.local/bin" \
         "$HOME/.config/hypr" \
         "$HOME/.config/caelestia" \
         "$HOME/.config/Thunar" \
         "$HOME/.config/fish/functions" \
         "$HOME/.config/environment.d" \
         "$HOME/.config/systemd/user/gnome-keyring-daemon.service.d"

# User binaries
if [ -f "$SCRIPT_DIR/custom/bin/sync-zapfast-theme.py" ]; then
    cp -f "$SCRIPT_DIR/custom/bin/sync-zapfast-theme.py" "$HOME/.local/bin/"
    chmod 755 "$HOME/.local/bin/sync-zapfast-theme.py"
fi
if [ -f "$SCRIPT_DIR/custom/bin/zapfast" ]; then
    cp -f "$SCRIPT_DIR/custom/bin/zapfast" "$HOME/.local/bin/"
    chmod 755 "$HOME/.local/bin/zapfast"
fi

# Hyprland configs
if [ -d "$SCRIPT_DIR/custom/configs/hypr" ]; then
    cp -rf "$SCRIPT_DIR/custom/configs/hypr/"* "$HOME/.config/hypr/"
fi

# Caelestia configs
if [ -d "$SCRIPT_DIR/custom/configs/caelestia" ]; then
    cp -rf "$SCRIPT_DIR/custom/configs/caelestia/"* "$HOME/.config/caelestia/"
fi

# Thunar configs (file actions & filee converter)
if [ -d "$SCRIPT_DIR/custom/configs/thunar" ]; then
    cp -rf "$SCRIPT_DIR/custom/configs/thunar/"* "$HOME/.config/Thunar/"
fi

# Fish shell configs & update/clean functions
if [ -d "$SCRIPT_DIR/custom/configs/fish" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/fish/config.fish" "$HOME/.config/fish/" 2>/dev/null || true
    if [ -d "$SCRIPT_DIR/custom/configs/fish/functions" ]; then
        cp -rf "$SCRIPT_DIR/custom/configs/fish/functions/"* "$HOME/.config/fish/functions/"
    fi
fi

# Environment.d
if [ -f "$SCRIPT_DIR/custom/configs/environment/filee.conf" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/environment/filee.conf" "$HOME/.config/environment.d/"
fi

# Browser flags (Brave, Chrome, Chromium, Codium)
if [ -d "$SCRIPT_DIR/custom/configs/browser-flags" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/browser-flags/"*.conf "$HOME/.config/" 2>/dev/null || true
fi

# Browser user defaults (disable background apps, clear browsing data on exit)
log "Configuring browser defaults for user (Brave, Chrome, Chromium)..."
if [ -f "$SCRIPT_DIR/custom/bin/configure-browser-defaults.py" ]; then
    python3 "$SCRIPT_DIR/custom/bin/configure-browser-defaults.py"
fi

# Filee configuration
if [ -d "$SCRIPT_DIR/custom/configs/filee" ]; then
    mkdir -p "$HOME/.config/Filee"
    cp -rf "$SCRIPT_DIR/custom/configs/filee/"* "$HOME/.config/Filee/"
fi

# Pre-initialize unprompted blank default keyring if none exists
if [ -d "$SCRIPT_DIR/custom/configs/keyrings" ]; then
    mkdir -p "$HOME/.local/share/keyrings"
    chmod 700 "$HOME/.local/share/keyrings"
    if [ ! -f "$HOME/.local/share/keyrings/Default.keyring" ]; then
        cp -f "$SCRIPT_DIR/custom/configs/keyrings/Default.keyring" "$HOME/.local/share/keyrings/"
        cp -f "$SCRIPT_DIR/custom/configs/keyrings/default" "$HOME/.local/share/keyrings/"
        chmod 600 "$HOME/.local/share/keyrings/"* 2>/dev/null || true
        ok "Pre-initialized unencrypted Default keyring (no password prompt)."
    fi
fi

# Legionaura RGB configuration
if [ -d "$SCRIPT_DIR/custom/configs/legionaura" ]; then
    mkdir -p "$HOME/.config/legionaura"
    cp -rf "$SCRIPT_DIR/custom/configs/legionaura/"* "$HOME/.config/legionaura/"
fi

# MIME default applications (Loupe, Haruna, Chrome, etc.)
if [ -f "$SCRIPT_DIR/custom/configs/mimeapps.list" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/mimeapps.list" "$HOME/.config/mimeapps.list"
fi

# Haruna shortcuts configuration (align PgUp/PgDown chapter navigation with IdeaPad |<< / >>| keycaps)
if [ -d "$SCRIPT_DIR/custom/configs/haruna" ]; then
    mkdir -p "$HOME/.config/haruna"
    cp -rf "$SCRIPT_DIR/custom/configs/haruna/"* "$HOME/.config/haruna/"
    ok "Haruna chapter/navigation shortcuts deployed."
fi

# EasyEffects DSP audio presets & configuration (tray/background mode, bypassed by default)
if [ -d "$SCRIPT_DIR/custom/configs/easyeffects" ]; then
    mkdir -p "$HOME/.config/easyeffects/db" \
             "$HOME/.local/share/easyeffects/output" \
             "$HOME/.local/share/easyeffects/irs"
    if [ -d "$SCRIPT_DIR/custom/configs/easyeffects/output" ]; then
        cp -rf "$SCRIPT_DIR/custom/configs/easyeffects/output/"* "$HOME/.local/share/easyeffects/output/"
    fi
    if [ -d "$SCRIPT_DIR/custom/configs/easyeffects/irs" ]; then
        cp -rf "$SCRIPT_DIR/custom/configs/easyeffects/irs/"* "$HOME/.local/share/easyeffects/irs/"
    fi
    if [ -f "$SCRIPT_DIR/custom/configs/easyeffects/db/easyeffectsrc" ]; then
        cp -f "$SCRIPT_DIR/custom/configs/easyeffects/db/easyeffectsrc" "$HOME/.config/easyeffects/db/easyeffectsrc"
    fi
    rm -f "$HOME/.local/share/easyeffects/autoload/input/"*.json \
          "$HOME/.local/share/easyeffects/autoload/output/"*.json 2>/dev/null || true
    ok "EasyEffects presets deployed (tray/background mode, bypassed by default)."
fi

# PipeWire native Nahimic speaker DSP (17AA38D3 FIR + EQ + LSP True-Peak Limiter)
if [ -d "$SCRIPT_DIR/custom/configs/pipewire" ]; then
    mkdir -p "$HOME/.config/pipewire/nahimic" "$HOME/.config/pipewire/pipewire.conf.d"
    if [ -f "$SCRIPT_DIR/custom/configs/pipewire/nahimic/17AA38D3_InternalSpeakers.wav" ]; then
        cp -f "$SCRIPT_DIR/custom/configs/pipewire/nahimic/17AA38D3_InternalSpeakers.wav" "$HOME/.config/pipewire/nahimic/"
    fi
    if [ -f "$SCRIPT_DIR/custom/configs/pipewire/pipewire.conf.d/10-nahimic-speakers.conf" ]; then
        sed "s|/home/hafidz|$HOME|g" "$SCRIPT_DIR/custom/configs/pipewire/pipewire.conf.d/10-nahimic-speakers.conf" \
            > "$HOME/.config/pipewire/pipewire.conf.d/10-nahimic-speakers.conf"
    fi
    ok "PipeWire Nahimic speaker DSP deployed."
fi

# Custom desktop entries, renamed applications, and hidden system tools
if [ -d "$SCRIPT_DIR/custom/configs/applications" ]; then
    mkdir -p "$HOME/.local/share/applications"
    cp -f "$SCRIPT_DIR/custom/configs/applications/"*.desktop "$HOME/.local/share/applications/"
    update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
    ok "Custom desktop entries and menu overrides deployed."
fi

# Autostart applications
if [ -d "$SCRIPT_DIR/custom/configs/autostart" ]; then
    mkdir -p "$HOME/.config/autostart"
    cp -f "$SCRIPT_DIR/custom/configs/autostart/"*.desktop "$HOME/.config/autostart/"
    ok "Autostart applications configured."
fi

# Ensure ProtonVPN and Mister Download Manager do not use XDG autostart (MDM uses systemd user service)
rm -f "$HOME/.config/autostart/protonvpn-app.desktop" "$HOME/.config/autostart/misterdownloadmanager.desktop" 2>/dev/null || true
if [ -f "$HOME/.local/share/misterdownloadmanager/downloads.json" ]; then
    python3 -c "
import json
p = '$HOME/.local/share/misterdownloadmanager/downloads.json'
try:
    with open(p, 'r') as f:
        d = json.load(f)
    if 'settings' in d:
        d['settings']['close_to_tray'] = True
        d['settings']['minimize_to_tray'] = True
        d['settings']['launch_on_startup'] = False
    with open(p, 'w') as f:
        json.dump(d, f, indent=2)
except Exception:
    pass
" 2>/dev/null || true
fi
if [ -f "$HOME/.config/Proton/VPN/app-config.json" ]; then
    python3 -c "
import json
p = '$HOME/.config/Proton/VPN/app-config.json'
try:
    with open(p, 'r') as f:
        d = json.load(f)
    d['connect_at_app_startup'] = None
    with open(p, 'w') as f:
        json.dump(d, f, indent=4)
except Exception:
    pass
" 2>/dev/null || true
fi
if [ -f "$HOME/.config/Proton/VPN/settings.json" ]; then
    python3 -c "
import json
p = '$HOME/.config/Proton/VPN/settings.json'
try:
    with open(p, 'r') as f:
        d = json.load(f)
    d['protocol'] = 'protun-smart'
    d['ipv6'] = False
    if 'features' in d and 'split_tunneling' in d['features']:
        st = d['features']['split_tunneling']
        st['enabled'] = True
        st['mode'] = 'exclude'
        if 'config_by_mode' in st and 'exclude' in st['config_by_mode']:
            st['config_by_mode']['exclude']['mode'] = 'exclude'
            st['config_by_mode']['exclude']['app_paths'] = [
                '/opt/Antigravity/antigravity',
                '/opt/Antigravity/resources/bin/language_server'
            ]
    with open(p, 'w') as f:
        json.dump(d, f, indent=4)
except Exception:
    pass
" 2>/dev/null || true
fi

# Set WARP default protocol to WireGuard and configure split tunneling exclusions
if command -v warp-cli >/dev/null 2>&1; then
    sudo systemctl enable --now warp-svc.service 2>/dev/null || true
    warp-cli tunnel protocol set WireGuard 2>/dev/null || true
    for host in daily-cloudcode-pa.googleapis.com jetski-webchannel.googleapis.com generativelanguage.googleapis.com oauth2.googleapis.com content-flashstation-pa.googleapis.com www.googleapis.com googleapis.com; do
        warp-cli tunnel host add "$host" 2>/dev/null || true
    done
    warp-cli disconnect 2>/dev/null || true
fi

# Enable GNOME/GeoClue location services by default so GPS quick toggle works immediately
if command -v gsettings >/dev/null 2>&1; then
    sudo systemctl unmask geoclue.service 2>/dev/null || true
    sudo systemctl start geoclue.service 2>/dev/null || true
    gsettings set org.gnome.system.location enabled true 2>/dev/null || true
fi

# Application icons
if [ -d "$SCRIPT_DIR/custom/icons/hicolor" ]; then
    mkdir -p "$HOME/.local/share/icons/hicolor"
    cp -rf "$SCRIPT_DIR/custom/icons/hicolor/"* "$HOME/.local/share/icons/hicolor/"
    sudo mkdir -p /usr/share/icons/hicolor/256x256/apps
    sudo cp -rf "$SCRIPT_DIR/custom/icons/hicolor/"* /usr/share/icons/hicolor/ 2>/dev/null || true
    gtk-update-icon-cache -f "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
    ok "Application icons deployed."
fi

# Aurora Upscale (Local Real-ESRGAN AI Image Upscaler)
if [ -d "$SCRIPT_DIR/custom/apps/aurora-upscale" ]; then
    log "Deploying Aurora Upscale application..."
    AURORA_DIR="$HOME/aurora-upscale"
    mkdir -p "$AURORA_DIR"
    cp -rf "$SCRIPT_DIR/custom/apps/aurora-upscale/"* "$AURORA_DIR/"
    chmod 755 "$AURORA_DIR/run.sh" "$AURORA_DIR/scripts/"*.sh
    ln -sf "$AURORA_DIR/run.sh" "$HOME/.local/bin/aurora-upscale"
    "$AURORA_DIR/scripts/fetch-realesrgan.sh" || warn "Aurora Upscale: failed to fetch realesrgan-ncnn-vulkan; run $AURORA_DIR/scripts/fetch-realesrgan.sh later."
    "$AURORA_DIR/scripts/install-desktop.sh" || warn "Aurora Upscale: desktop entry installation encountered a warning."
    ok "Aurora Upscale installed ($AURORA_DIR + app menu + ~/.local/bin/aurora-upscale)."
fi

# User systemd units
if [ -f "$SCRIPT_DIR/custom/configs/systemd/filee.service" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/systemd/filee.service" "$HOME/.config/systemd/user/"
fi
if [ -f "$SCRIPT_DIR/custom/configs/systemd/wipe-clipboard.service" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/systemd/wipe-clipboard.service" "$HOME/.config/systemd/user/"
fi
if [ -f "$SCRIPT_DIR/custom/configs/systemd/caelestia-theme-auto.service" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/systemd/caelestia-theme-auto.service" "$HOME/.config/systemd/user/"
fi
if [ -f "$SCRIPT_DIR/custom/configs/systemd/caelestia-theme-auto.timer" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/systemd/caelestia-theme-auto.timer" "$HOME/.config/systemd/user/"
fi
if [ -f "$SCRIPT_DIR/custom/configs/systemd/user/misterdownloadmanager.service" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/systemd/user/misterdownloadmanager.service" "$HOME/.config/systemd/user/"
fi
if [ -f "$SCRIPT_DIR/custom/configs/systemd/gnome-keyring-daemon.service.d/override.conf" ]; then
    cp -f "$SCRIPT_DIR/custom/configs/systemd/gnome-keyring-daemon.service.d/override.conf" \
          "$HOME/.config/systemd/user/gnome-keyring-daemon.service.d/"
fi

ok "User configurations and dotfiles deployed."

# ------------------------------------------------------------------------------
# 10. Wallpapers & Livewall Initialization
# ------------------------------------------------------------------------------
log "Deploying wallpapers..."
if command -v git-lfs >/dev/null 2>&1 && [ -d "$SCRIPT_DIR/.git" ]; then
    log "Pulling Git LFS animated wallpapers..."
    (cd "$SCRIPT_DIR" && git lfs install --local >/dev/null 2>&1 && git lfs pull --include="wallpapers/Animated/*") || warn "Git LFS pull failed; animated wallpapers may remain LFS pointers."
fi
mkdir -p "$HOME/Pictures/Wallpapers/Animated" "$HOME/Pictures/Wallpapers/Static"
if [ -d "$SCRIPT_DIR/wallpapers/Animated" ]; then
    cp -rn "$SCRIPT_DIR/wallpapers/Animated/"* "$HOME/Pictures/Wallpapers/Animated/" 2>/dev/null || true
fi
if [ -d "$SCRIPT_DIR/wallpapers/Static" ]; then
    cp -rn "$SCRIPT_DIR/wallpapers/Static/"* "$HOME/Pictures/Wallpapers/Static/" 2>/dev/null || true
fi

# Seed initial default wallpaper (Anime-Summer-Girl-1080p.png) if state not set
mkdir -p "$HOME/.local/state/caelestia/wallpaper"
if [ ! -f "$HOME/.local/state/caelestia/wallpaper/path.txt" ] && [ -f "$HOME/Pictures/Wallpapers/Static/Anime-Summer-Girl-1080p.png" ]; then
    echo "$HOME/Pictures/Wallpapers/Static/Anime-Summer-Girl-1080p.png" > "$HOME/.local/state/caelestia/wallpaper/path.txt"
fi

log "Pregenerating live wallpaper thumbnails..."
/usr/local/bin/caelestia-livewall pregenerate 2>/dev/null || true
ok "Wallpapers deployed and thumbnails generated."

# ------------------------------------------------------------------------------
# 11. Fonts Deployment (Google Sans Flex & System Fonts)
# ------------------------------------------------------------------------------
log "Deploying fonts (Google Sans Flex, MS Fonts, Icons)..."
mkdir -p "$HOME/.local/share/fonts"
sudo mkdir -p /usr/local/share/fonts

if [ -f "$SCRIPT_DIR/assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf" ]; then
    cp -f "$SCRIPT_DIR/assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf" \
          "$HOME/.local/share/fonts/"
    sudo cp -f "$SCRIPT_DIR/assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf" \
          /usr/local/share/fonts/
fi

fc-cache -f >/dev/null 2>&1 || true
ok "Font cache refreshed."

# ------------------------------------------------------------------------------
# 12. Build & Install Caelestia Shell from Source
# ------------------------------------------------------------------------------
if [ -f /usr/lib/libcava.so.1 ] && ldd /usr/lib/libcava.so.1 2>/dev/null | grep -q 'not found'; then
    log "Detected broken libcava shared library link; rebuilding libcava..."
    "$AUR_HELPER" -S --rebuild --noconfirm libcava
fi
QS_BIN="$(command -v qs || true)"
if [ -n "$QS_BIN" ] && ldd "$QS_BIN" 2>/dev/null | grep -q 'not found'; then
    log "Detected broken quickshell shared library link; rebuilding quickshell-git..."
    "$AUR_HELPER" -S --rebuild --noconfirm quickshell-git
fi

log "Building and installing Caelestia Shell from fork source..."
cd "$SCRIPT_DIR"

cmake -B build -G Ninja \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_INSTALL_PREFIX=/ \
    -DVERSION=2.6.0 \
    -DDISTRIBUTOR="Caelestia-Fork (custom build)"

# Guard against OOM/thrashing during C++ linking on <=12GB RAM laptops
TOTAL_MEM_KB=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
BUILD_JOBS="$(nproc)"
if [ "$TOTAL_MEM_KB" -lt 12000000 ] && [ "$BUILD_JOBS" -gt 4 ]; then
    BUILD_JOBS=4
fi
cmake --build build -j"$BUILD_JOBS"
sudo cmake --install build

# Post-install shared library integrity check
BROKEN_LIBS=$(find /usr/lib/qt6/qml/Caelestia -name '*.so' -exec ldd {} + 2>/dev/null | grep 'not found' || true)
if [ -n "$BROKEN_LIBS" ]; then
    warn "Detected missing shared libraries in Caelestia plugins:\n$BROKEN_LIBS"
else
    ok "Caelestia Shell compiled, installed, and verified (all shared library links intact)."
fi

# ------------------------------------------------------------------------------
# 13. System Patches (theme.py, ProtonVPN Keyring, Filee Tray, PAM nodelay)
# ------------------------------------------------------------------------------
log "Applying system compatibility patches..."
sudo /usr/local/bin/patch-caelestia-customizations.sh
ok "All system compatibility patches applied."

# ------------------------------------------------------------------------------
# 14. Enable User Systemd Services
# ------------------------------------------------------------------------------
log "Enabling user systemd services..."
systemctl --user daemon-reload || true
systemctl --user enable filee.service || true
systemctl --user enable misterdownloadmanager.service || true
systemctl --user enable wipe-clipboard.service || true
systemctl --user enable --now caelestia-theme-auto.timer || true
systemctl --user enable 9router.service 2>/dev/null || true
ok "User services enabled."

# ------------------------------------------------------------------------------
# 15. Completion Banner
# ------------------------------------------------------------------------------
echo -e "\n${GREEN}${BOLD}"
echo "====================================================================="
echo "       Installation & Setup Completed Successfully!                  "
echo "====================================================================="
echo -e "${RESET}"
echo -e "Summary of configured features:"
echo -e " • ${BOLD}Boot & Login${RESET}: GDM autologin to Hyprland, passwordless GNOME Keyring unlock, & NumLock on boot"
echo -e " • ${BOLD}Auto Theme Switcher${RESET}: Dark mode at 17:00, Light mode at 05:00 with desktop notification"
echo -e " • ${BOLD}Secure Boot${RESET}: sbctl key manager & automatic pacman kernel signing hook configured"
echo -e " • ${BOLD}Caelestia Shell${RESET}: Custom build with live video wallpaper & quick toggles (Location, Dolby/EasyEffects, Airplane, WARP)"
echo -e " • ${BOLD}Display & Projector${RESET}: Win+P / Fn+Display presentation switcher (Mirror, Extend, PC/Second only) & wdisplays"
echo -e " • ${BOLD}Default Media Stack${RESET}: Loupe (image viewer) & Haruna (video player) configured as default MIME"
echo -e " • ${BOLD}Wi-Fi Hotspot${RESET}: create_ap concurrent tethering with WPA3 Transition & Status bar indicator"
echo -e " • ${BOLD}Hardware & Audio${RESET}: Legionaura RGB controller & EasyEffects audio tuning with LSP plugins"
echo -e " • ${BOLD}Live Wallpaper Engine${RESET}: mpvpaper hardware-accelerated, thumbnails pregenerated"
echo -e " • ${BOLD}Third-Party Apps${RESET}: Antigravity, ZapFast, Brave, Chrome, Filee, Craft Suite, Telegram"
echo -e " • ${BOLD}Aurora Upscale${RESET}: Local 2x/4x/8x Real-ESRGAN AI image upscaler (GPU Vulkan + Material You)"
echo -e " • ${BOLD}Performance & Anti-OOM${RESET}: Swappiness 100, power-profiles-daemon, full CPU thread build flags"
echo -e " • ${BOLD}TCP Congestion Control${RESET}: TCP ROCCET v2 (DKMS) + fq pacing default, boot modules: cubic, reno, bbr3, roccet_v2"
echo -e " • ${BOLD}Fonts${RESET}: Google Sans Flex, MS Fonts, JetBrains Mono, Cascadia Code Nerd"
echo -e " • ${BOLD}Filee${RESET}: Background converter service & radial menu shortcut ready"
echo -e " • ${BOLD}Wallpapers${RESET}: 20 animated video wallpapers (10-bit HEVC 165fps via Git LFS) + static wallpapers (default: Anime-Summer-Girl-1080p.png) deployed\n"
echo -e "Tip: You can change live wallpapers anytime with ${CYAN}SUPER + SHIFT + W${RESET} or via Caelestia launcher!\n"
