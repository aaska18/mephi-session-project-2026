#!/bin/bash
set -Eeuo pipefail
export LC_ALL=C
[[ $EUID == 0 ]] || exit 1
cd /root
D=/root/MEPHI
mkdir -p -m700 "$D"
exec 3>>"$D/history.out"
BASH_XTRACEFD=3
set -x
web=/mephi-web
p=/data/mephi-2026
if [[ ${1:-} == setup ]]; then
disk=${2:?Specify empty disk}
[[ $disk =~ ^/dev/(sd[b-z]|vd[b-z])$ && -b $disk ]]
[[ $(lsblk -ndo TYPE "$disk") == disk ]]
[[ $(lsblk -nr "$disk" | wc -l) == 1 ]]
[[ -z $(wipefs -n "$disk") ]]
! grep -q MEPHI_WEB /etc/fstab || exit 1
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
read -rp "Type FORMAT $disk to erase this empty virtual disk: " reply
[[ $reply == "FORMAT $disk" ]]
hostnamectl set-hostname mephi-2026.domain.local
nic=$(ip -4 route show default | awk 'NR==1{print $5}')
uuid=$(nmcli -g GENERAL.CON-UUID device show "$nic")
nmcli connection modify uuid "$uuid" ipv4.method auto connection.autoconnect yes
nmcli connection up uuid "$uuid"
ping -c 4 8.8.8.8 > "$D/ping.out"
dnf -y upgrade
dnf -y install nginx libcap-ng-utils libcap dnf-plugins-core acl parted e2fsprogs policycoreutils-python-utils curl libpcap
tmp=$(mktemp -d /tmp/mephi.XXXXXX)
dnf download --destdir="$tmp" tcpdump
rpm -Uvh --replacepkgs "$tmp"/tcpdump-*.rpm
parted -s "$disk" mklabel gpt mkpart primary ext4 1MiB 100%
udevadm settle
mkfs.ext4 -L MEPHI_WEB "${disk}1"
mkdir -p "$web"
echo 'LABEL=MEPHI_WEB /mephi-web ext4 defaults 0 2' >> /etc/fstab
systemctl daemon-reload
mount "$web"
groupadd -g 4444 curators
groupadd developers
for i in 1 2 3; do useradd -m -u "550$i" -G developers "user$i"; done
for i in 1 2; do useradd -m -G curators "curator$i"; done
mkdir -p /data
mkdir "$p"
chown root:developers "$p"
chmod 2770 "$p"
setfacl -m g:curators:r-x,d:u::rwx,d:g::rwx,d:g:curators:r-x,d:m::rwx,d:o::--- "$p"
bin=$(command -v tcpdump)
chmod u-s "$bin"
setcap cap_net_raw,cap_net_admin=ep "$bin"
[[ $(getenforce) != Disabled ]]
sed -i 's/^SELINUX=.*/SELINUX=enforcing/' /etc/selinux/config
setenforce 1
echo 'Hello from Student: 265211' > "$web/index.html"
chmod 755 "$web"
chmod 644 "$web/index.html"
semanage fcontext -a -t httpd_sys_content_t '/mephi-web(/.*)?'
restorecon -Rv "$web"
cp -a /etc/nginx/nginx.conf /root/nginx.original
cat >/etc/nginx/nginx.conf <<'CONF'
user nginx;
events { worker_connections 512; }
http {
    include /etc/nginx/mime.types;
    server {
        listen 80 default_server;
        listen [::]:80 default_server;
        server_name localhost;
        root /mephi-web;
        index index.html;
    }
}
CONF
mkdir -p /etc/systemd/system/nginx.service.d
printf '[Unit]\nRequiresMountsFor=/mephi-web\n' >/etc/systemd/system/nginx.service.d/web.conf
systemctl daemon-reload
nginx -t
systemctl enable nginx
systemctl restart nginx
cp -a /etc/pam.d/login /root/login.original
sed -i '1i account required pam_succeed_if.so user notingroup curators' /etc/pam.d/login
sed -i '/^PASS_MAX_DAYS/d' /etc/login.defs
echo 'PASS_MAX_DAYS 90' >> /etc/login.defs
for u in $(awk -F: '$3>=1000 && $3<60000 && $7 !~ /(nologin|false)$/ {print $1}' /etc/passwd); do chage -M 90 "$u"; done
cat >> /etc/security/pwquality.conf <<'CONF'

minlen = 12
dcredit = 0
ucredit = 0
lcredit = 0
ocredit = 0
enforce_for_root
CONF
grep pam_pwquality /etc/pam.d/system-auth
systemctl set-default multi-user.target
cat /proc/sys/kernel/random/boot_id >/root/mephi-boot
echo 'Set passwords and reboot'
elif [[ ${1:-} == collect ]]; then
[[ $(cat /root/mephi-boot) != $(cat /proc/sys/kernel/random/boot_id) ]]
cd "$D"
hostname
findmnt /mephi-web
systemctl is-enabled nginx
systemctl is-active nginx
getenforce | tee getenforce.out
grep -qx Enforcing getenforce.out
dnf history list --reverse >dnf.out || dnf history list >dnf.out
journalctl -b -u nginx --no-pager >journalctl.out
bin=$(command -v tcpdump)
getcap "$bin" | tee getcap.out
runuser -u user1 -- timeout 8 "$bin" -p -i lo -c 1 icmp >tcpdump.out 2>&1 &
pid=$!
sleep 1
ping -c 2 127.0.0.1
wait "$pid"
for u in user1 user2 user3; do
 f="$p/test-$u"
 runuser -u "$u" -- touch "$f"
 for v in user1 user2 user3; do runuser -u "$v" -- sh -c 'echo ok >> "$1"' sh "$f"; done
 for v in curator1 curator2; do
 runuser -u "$v" -- cat "$f" >/dev/null
 if runuser -u "$v" -- test -w "$f"; then exit 1; fi
 done
 if runuser -u nobody -- test -r "$f"; then exit 1; fi
done
{ stat "$p" "$p"/test-* "$web" "$web/index.html" "$bin"; getfacl -p "$p" "$p"/test-*; ls -Zd "$web" "$web/index.html"; } >stat.out
cp /etc/{fstab,passwd,group} /etc/security/pwquality.conf /etc/nginx/nginx.conf /etc/pam.d/login "$web/index.html" .
awk -F: 'BEGIN{OFS=":"} $2 !~ /^(!*|[*])$/ {$2="REDACTED"} {print}' /etc/shadow >shadow
curl -fsS http://localhost/ | tee curl.out
grep -Fxq 'Hello from Student: 265211' curl.out
set +x
tar -C /root -czf /root/mephi.tar.gz MEPHI
echo 'OK'
else echo 'Use setup /dev/sdb or collect'; exit 1; fi
