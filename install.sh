#!/bin/bash

if [ "$EUID" -ne 0 ]; then 
    echo "root 권한이 필요합니다. sudo로 재실행합니다..."
    sudo "$0" "$@"
    exit
fi

echo "인증서 다운로드 중..."
wget http://192.168.49.1:8181/netshare.p12 -O /tmp/netshare.p12

echo "인증서 설치 중..."
openssl pkcs12 -in /tmp/netshare.p12 -passin pass:123456 -out /etc/ssl/certs/netshare.crt -nokeys -clcerts
openssl pkcs12 -in /tmp/netshare.p12 -passin pass:123456 -out /etc/ssl/private/netshare.key -nocerts -nodes

echo "VPN 연결 설정 중..."
cat > /etc/ppp/peers/NetShare <<EOF
remotename NetShare
linkname NetShare
ipparam NetShare
pty "sstpc --cert-warn --save-server-route --nolaunchpppd 192.168.49.1:8383"
name def
password 0000
usepeerdns
require-pap
refuse-eap
refuse-chap
refuse-mschap
refuse-mschap-v2
noauth
noipdefault
defaultroute
noccp
EOF

echo "인증 정보 추가 중..."
grep -q "^def NetShare 0000" /etc/ppp/pap-secrets || echo "def NetShare 0000 *" >> /etc/ppp/pap-secrets

echo "프록시 설정 중..."
export http_proxy="http://192.168.49.1:8282"
export https_proxy="http://192.168.49.1:8282"

echo "VPN 연결 중..."
sstpc --cert-warn --user def --password 0000 --save-server-route 192.168.49.1:8383 --nohdlc --call NetShare

echo "완료"
