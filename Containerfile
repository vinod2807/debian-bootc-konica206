# Debian 13 Trixie (Stable) bootc image for /dev/sda7, derived from the moving
# upstream :latest tag. No bootloader is installed by bootc: the machine's GRUB
# lives on /dev/sda3 and gets its entries from /boot/grub2/custom.cfg there.
FROM ghcr.io/daemoncores/debian-bootc:latest

# Crash/freeze fixes from vinod2807/linux-pc-crash-fixes (see docs/CRASH-FIXES.md).
# bootc reads the kargs.d TOML and applies the kernel arguments at install time
# and to existing systems on upgrade; modprobe.d is the belt-and-braces copy.
COPY files/system/usr/lib/bootc/kargs.d/90-linux-pc-crash-fixes.toml /usr/lib/bootc/kargs.d/90-linux-pc-crash-fixes.toml
COPY files/system/etc/modprobe.d/90-linux-pc-crash-fixes.conf /etc/modprobe.d/90-linux-pc-crash-fixes.conf

# Flatpak, CUPS and the updater-script prerequisites are installed into the
# image (local-only add-ons must not rely on bootc overlay). The auxiliary
# DaemonCores APT source is currently broken, so use Debian's own repos.
# gnome-keyring provides the org.freedesktop.secrets D-Bus service that
# libsecret clients (e.g. ZapFast) need; gcr provides the SystemPrompter used
# to create and unlock keys. Both are Recommends, so name them explicitly
# because this block uses --no-install-recommends.
RUN rm -f /etc/apt/sources.list.d/debian-bootc.sources && \
    mkdir -p /var/lib/apt/lists/partial && \
    apt-get update -qq && \
    apt-get install -y --no-install-recommends \
        adwaita-icon-theme-legacy gnome-themes-extra-data librsvg2-common flatpak bubblewrap xdg-dbus-proxy curl gh jq python3 unzip \
        cups libcups2t64 libcupsimage2t64 \
        xfce4 xfce4-goodies lightdm lightdm-gtk-greeter xorg \
        dbus-x11 xdg-utils system-config-printer polkitd \
        gnome-keyring gcr \
        xdg-desktop-portal xdg-desktop-portal-gtk xdg-user-dirs \
        sane-airscan \
        samba samba-common samba-common-bin samba-libs \
        samba-dsdb-modules samba-vfs-modules smbclient cifs-utils \
        fastfetch \
        fonts-indic fonts-knda fonts-lohit-knda fonts-gubbi fonts-navilu \
        fonts-noto-core fonts-noto-color-emoji fonts-symbola \
        fonts-dejavu-core fonts-dejavu-mono \
        network-manager network-manager-gnome && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# The system-level Flatpak remote is part of the image, not local state.
COPY files/flatpak/remotes.d/ /etc/flatpak/remotes.d/

# NetworkManager: manage all interfaces and provide a DHCP profile that
# matches any Ethernet device, so networking works without a manual setup.
COPY files/networkmanager/10-manage-all.conf /etc/NetworkManager/conf.d/
COPY files/networkmanager/wired-dhcp.nmconnection /etc/NetworkManager/system-connections/
RUN chmod 600 /etc/NetworkManager/system-connections/wired-dhcp.nmconnection

# The upstream base image enables ifupdown2 whose autoconf rewrites
# /etc/network/interfaces on every boot. When its DHCP probe succeeds it adds
# a "dhcp" stanza for the NIC that NetworkManager already manages, so both run
# a DHCP client on the same interface and NM ends up connected without a route.
# Ship an interfaces file without the autoconf marker and mask networking.service
# so NetworkManager is the only DHCP client.
COPY files/network/interfaces /etc/network/interfaces
RUN mkdir -p /etc/systemd/system && \
    ln -sf /dev/null /etc/systemd/system/networking.service

# XFCE on Xorg with LightDM autologin for vinod.
COPY files/lightdm/ /etc/lightdm/lightdm.conf.d/
COPY files/autostart/ /etc/xdg/autostart/

# bootc keeps /var across upgrades while /usr is replaced atomically, so the
# fontconfig cache can be stale after an upgrade. Refresh it at every boot.
COPY files/fonts/fontconfig-cache.service /etc/systemd/system/fontconfig-cache.service
RUN systemctl enable fontconfig-cache.service

# XFCE's shipped default asks for the Tango icon theme, which is not installed;
# use AdwaitaLegacy instead so the applications menu gets its category icons.
RUN sed -i \
        -e 's#<property name="IconThemeName" type="string" value="Tango"/>#<property name="IconThemeName" type="string" value="AdwaitaLegacy"/>#' \
        -e 's#<property name="ThemeName" type="string" value="Xfce"/>#<property name="ThemeName" type="string" value="Adwaita-dark"/>#' \
        /etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml

# Locale, logind session registration and the session environment. Without
# pam_systemd, logind does not see the session and shutdown/reboot is greyed out.
# The upstream image ships /usr/lib/locale -> var/usr/lib/locale, which resolves
# relative to /usr/lib and is broken; point it at the real /var location so
# LANG=C.UTF-8 actually works (otherwise bash warns on every shell start).
RUN printf 'LANG=C.UTF-8\n' > /etc/default/locale && \
    ln -sfn ../../var/usr/lib/locale /usr/lib/locale && \
    (grep -q pam_systemd /etc/pam.d/lightdm || \
        sed -i '/pam_loginuid.so/a session  required        pam_systemd.so' /etc/pam.d/lightdm)
RUN mkdir -p /etc/environment.d && \
    printf 'LANG=C.UTF-8\nXDG_DATA_DIRS=/home/vinod/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share\n' \
        > /etc/environment.d/flatpak.conf
RUN systemctl disable systemd-networkd.service 2>/dev/null || true; \
    systemctl enable lightdm.service cups.service systemd-logind.service dbus.service polkit.service NetworkManager.service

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
