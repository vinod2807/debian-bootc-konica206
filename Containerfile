# Debian 13 Trixie (Stable) bootc image for /dev/sda7, derived from the moving
# upstream :latest tag. No bootloader is installed by bootc: the machine's GRUB
# lives on /dev/sda3 and gets its entries from /boot/grub2/custom.cfg there.
FROM ghcr.io/daemoncores/debian-bootc:latest

# Flatpak, CUPS and the updater-script prerequisites are installed into the
# image (local-only add-ons must not rely on bootc overlay). The auxiliary
# DaemonCores APT source is currently broken, so use Debian's own repos.
RUN rm -f /etc/apt/sources.list.d/debian-bootc.sources && \
    mkdir -p /var/lib/apt/lists/partial && \
    apt-get update -qq && \
    apt-get install -y --no-install-recommends \
        flatpak bubblewrap xdg-dbus-proxy curl jq python3 unzip \
        cups libcups2t64 libcupsimage2t64 \
        xfce4 xfce4-goodies lightdm lightdm-gtk-greeter xorg \
        dbus-x11 xdg-utils system-config-printer && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# The system-level Flatpak remote is part of the image, not local state.
COPY files/flatpak/remotes.d/ /etc/flatpak/remotes.d/

# XFCE on Xorg with LightDM autologin for vinod.
COPY files/lightdm/ /etc/lightdm/lightdm.conf.d/
RUN systemctl enable lightdm.service cups.service

# The password hash is supplied as a BuildKit secret (GitHub Actions secret
# VINOD_PASSWORD_HASH); it is never stored in the image layers or this repo.
RUN --mount=type=secret,id=password_hash \
    PASSWORD_HASH="$(cat /run/secrets/password_hash)" && \
    mkdir -p /var/home && \
    (id vinod >/dev/null 2>&1 || useradd -m -u 1000 -s /bin/bash vinod) && \
    echo "vinod:$PASSWORD_HASH" | chpasswd -e && \
    echo "root:$PASSWORD_HASH" | chpasswd -e && \
    usermod -aG sudo vinod && \
    printf 'vinod ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/99-vinod && \
    chmod 0440 /etc/sudoers.d/99-vinod

RUN bootc container lint
