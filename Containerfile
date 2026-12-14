FROM quay.io/fedora/fedora-bootc:44

ARG K0S_VERSION=v1.36.4+k0s.1

ARG TAILSCALE_VERSION=1.106.5
ARG NETBIRD_VERSION=0.85.1

ARG HOSTNAME=k0first
ARG SSH_AUTHORIZED_KEYS

ARG TARGETARCH

# Set hostname
RUN echo "$HOSTNAME" > /etc/hostname && \
		echo "127.0.0.1	$HOSTNAME" >> /etc/hosts && \
		echo "::1		$HOSTNAME" >> /etc/hosts

# Setup SSH
RUN set -eu; mkdir -p /usr/ssh && \
    echo 'AuthorizedKeysFile /usr/ssh/%u.keys .ssh/authorized_keys .ssh/authorized_keys2' >> /etc/ssh/sshd_config.d/30-auth-system.conf && \
	echo 'PasswordAuthentication no' >> /etc/ssh/sshd_config.d/10-no-password-auth.conf
RUN [ -z "$SSH_AUTHORIZED_KEYS" ] || echo "$SSH_AUTHORIZED_KEYS" > /usr/ssh/root.keys

# Install qemu-guest-agent
RUN dnf install -y qemu-guest-agent && \
		dnf clean all && \
		systemctl enable qemu-guest-agent

# Install tailscale
RUN curl "https://pkgs.tailscale.com/stable/fedora/tailscale.repo" -o "/etc/yum.repos.d/tailscale.repo" && \
    dnf install -y tailscale-$TAILSCALE_VERSION && \
    dnf clean all && \
    systemctl enable tailscaled

# Install netbird
# SYSTEMD_OFFLINE=1 makes systemctl behave as if inside a chroot, so the rpm %post
# (which runs `netbird service install` and `netbird service start`) succeeds during
# the build instead of failing because no systemd is running as PID 1.
COPY ./config/netbird.repo /etc/yum.repos.d/netbird.repo
RUN SYSTEMD_OFFLINE=1 dnf install -y netbird-$NETBIRD_VERSION && \
    dnf clean all && \
    systemctl enable netbird

# Install other tools
RUN dnf install -y fish htop jq plocate rsync screen tcpdump tmux tree vim yq git nfs-utils wireguard-tools cri-tools && \
		dnf clean all

# Install k9s
RUN dnf install -y "https://github.com/derailed/k9s/releases/latest/download/k9s_linux_$TARGETARCH.rpm" && \
		dnf clean all

# Set fish as default shell
RUN usermod -s /usr/bin/fish root

# Install k0s
RUN curl -sSLf https://get.k0s.sh | K0S_VERSION=$K0S_VERSION sh

# Import default k0s configuration
COPY ./config/k0s.yaml /etc/k0s/k0s.yaml
RUN yq -i ".spec.api.sans = [\"$HOSTNAME\",\"$HOSTNAME.ts.lolloandr.com\",\"$HOSTNAME.lolloandr.com\"]" /etc/k0s/k0s.yaml

# Set global environment variables
RUN echo "KUBECONFIG=/var/lib/k0s/pki/admin.conf" >> /etc/environment && \
		echo "EDITOR=vim" >> /etc/environment

# Make some paths needed by k0s writable and create useful paths
RUN mkdir -p /var/opt/cni && ln -s /var/opt/cni /opt/cni && \
		mkdir -p /var/libexec/k0s && ln -s /var/libexec/k0s /usr/libexec/k0s && \
		mkdir -p /opt/local-path-provisioner && \
		mkdir -p /var/lib/kubelet/plugins && \
		mkdir -p /var/lib/kubelet/plugins_registry

# Set up firstboot service
COPY ./config/firstboot.service /usr/local/lib/systemd/system/firstboot.service
COPY ./config/firstboot.sh /usr/local/lib/bin/firstboot.sh
RUN mkdir /etc/firstboot.d && \
		systemctl enable firstboot

RUN bootc container lint
