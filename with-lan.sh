#!/bin/bash

if [ "$EUID" -ne 0 ]; then 
    sudo "$0" "$@"
    exit
fi

echo "패키지 설치 중..."
apt -o Acquire::http::Proxy="http://192.168.49.1:8282" update 2>/dev/null
apt -o Acquire::http::Proxy="http://192.168.49.1:8282" install sstp-client ppp wget curl openssl dnsmasq iptables-persistent -y 2>/dev/null || {
    curl -x http://192.168.49.1:8282 -L -O http://deb.debian.org/debian/pool/main/s/sstp-client/libsstp-api-0_1.0.20-1+b2_armhf.deb
    curl -x http://192.168.49.1:8282 -L -O http://deb.debian.org/debian/pool/main/libe/libevent/libevent-2.1-7t64_2.1.12-stable-11_armhf.deb
    curl -x http://192.168.49.1:8282 -L -O http://deb.debian.org/debian/pool/main/s/sstp-client/sstp-client_1.0.20-1+b2_armhf.deb
    dpkg -i libevent-2.1-7t64_*.deb libsstp-api-0_*.deb sstp-client_*.deb
    apt install dnsmasq iptables-persistent -y
}

echo "인증서 다운로드 중..."
curl -x http://192.168.49.1:8282 http://192.168.49.1:8181/netshare.p12 -o /tmp/netshare.p12 2>/dev/null

echo "인증서 설치 중..."
openssl pkcs12 -in /tmp/netshare.p12 -passin pass:123456 -out /etc/ssl/certs/netshare.crt -nokeys -clcerts 2>/dev/null
openssl pkcs12 -in /tmp/netshare.p12 -passin pass:123456 -out /etc/ssl/private/netshare.key -nocerts -nodes 2>/dev/null

echo "VPN 연결 설정 중..."
cat > /etc/ppp/peers/NetShare <<'EOF'
remotename NetShare
linkname NetShare
ipparam NetShare
pty "sstpc --cert-warn --save-server-route --nolaunchpppd --user def --password 0000 192.168.49.1:8383"
name def
usepeerdns
require-pap
refuse-eap
refuse-chap
refuse-mschap
refuse-mschap-v2
noauth
replacedefaultroute
noccp
EOF

grep -q "^def NetShare 0000" /etc/ppp/pap-secrets || echo "def NetShare 0000 *" >> /etc/ppp/pap-secrets

echo "라우팅 스크립트 생성 중..."
cat > /usr/local/bin/vpn-route-setup.sh <<'EOF'
#!/bin/bash
sleep 3
ip route del default via 192.168.49.1 dev wlan0 2>/dev/null
ip route add default via 192.168.113.1 dev ppp0 2>/dev/null
echo "nameserver 8.8.8.8" > /etc/resolv.conf
echo "nameserver 1.1.1.1" >> /etc/resolv.conf
ip addr add 10.0.0.1/24 dev eth0 2>/dev/null
ip link set eth0 up 2>/dev/null
EOF
chmod +x /usr/local/bin/vpn-route-setup.sh

echo "VPN 자동 시작 서비스 생성 중..."
cat > /etc/systemd/system/netshare-vpn.service <<'EOF'
[Unit]
Description=NetShare VPN Connection
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStartPre=/bin/sleep 5
ExecStart=/usr/sbin/pppd call NetShare
ExecStartPost=/bin/sleep 3
ExecStartPost=/usr/local/bin/vpn-route-setup.sh
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

echo "DHCP 서버 설정 중..."
cat > /etc/dnsmasq.conf <<'EOF'
interface=eth0
dhcp-range=10.0.0.10,10.0.0.100,12h
dhcp-option=3,10.0.0.1
dhcp-option=6,8.8.8.8,1.1.1.1
bind-interfaces
EOF

echo "IP 포워딩 활성화 중..."
mkdir -p /etc/sysctl.d
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/99-netshare.conf
sysctl -p /etc/sysctl.d/99-netshare.conf 2>/dev/null

echo "NAT 설정 중..."
iptables -t nat -A POSTROUTING -o ppp0 -j MASQUERADE
iptables -A FORWARD -i ppp0 -o eth0 -m state --state RELATED,ESTABLISHED -j ACCEPT
iptables -A FORWARD -i eth0 -o ppp0 -j ACCEPT
netfilter-persistent save 2>/dev/null

echo "서비스 활성화 중..."
systemctl enable netshare-vpn.service 2>/dev/null
systemctl enable dnsmasq 2>/dev/null
systemctl daemon-reload

echo "eth0 인터페이스 설정 중..."
ip addr add 10.0.0.1/24 dev eth0 2>/dev/null
ip link set eth0 up 2>/dev/null

echo "VPN 연결 중..."
systemctl start netshare-vpn.service
sleep 5

echo "DHCP 서버 시작 중..."
systemctl restart dnsmasq

echo ""
echo "===== 설치 완료 ====="
echo "VPN: ppp0 (192.168.113.x)"
echo "LAN: eth0 (10.0.0.1)"
echo "DHCP: 10.0.0.10 ~ 10.0.0.100"
echo ""
echo "재부팅 권장: sudo reboot"
