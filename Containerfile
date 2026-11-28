# Debian bootc image for /dev/sda7, derived from the moving upstream tag.
# No bootloader is installed by bootc: the machine's GRUB lives on /dev/sda3
# and gets its entries from /boot/grub2/custom.cfg there.
FROM ghcr.io/bootcrew/debian-bootc:latest

# The upstream image strips dpkg metadata, so `apt-get install` cannot work.
# Download the needed .deb files and unpack them straight into the image.
# - ostree/podman/conmon/crun are required by `bootc install to-filesystem`
# - sudo + the vinod user are for console login on the installed system
RUN mkdir -p /var/lib/apt/lists/partial && \
    apt-get update -qq && \
    cd /tmp && apt-get download -qq ostree podman libsubid6 conmon crun sudo && \
    for d in *.deb; do dpkg-deb -x "$d" /; done && \
    rm -f /tmp/*.deb && \
    rm -rf /var/lib/apt/lists/*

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
