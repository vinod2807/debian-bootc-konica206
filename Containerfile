# Debian 13 Trixie (Stable) bootc image for /dev/sda7, derived from the moving
# upstream :latest tag. No bootloader is installed by bootc: the machine's GRUB
# lives on /dev/sda3 and gets its entries from /boot/grub2/custom.cfg there.
FROM ghcr.io/daemoncores/debian-bootc:latest

# The base image already ships ostree/podman/conmon/crun/sudo, so no apt step
# is needed (and its auxiliary APT repo is currently broken).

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
