#!/usr/bin/env bash
set -Eeuo pipefail
die() { echo "$*" >&2; exit 1; }
. /etc/os-release
[[ $ID == ubuntu && ( $VERSION_ID == 24.04 || $VERSION_ID == 26.04 ) && $(dpkg --print-architecture) == amd64 ]] || die 'Unsupported build platform'
out="$PWD/dist"
mkdir -p "$out"
bin=/usr/sbin/nginx
conf=/etc/nginx
apt-get update
apt-get install -y --no-install-recommends --no-remove build-essential libxslt1-dev libgd-dev libgeoip-dev libperl-dev libgoogle-perftools-dev libpcre2-dev zlib1g-dev perl curl ca-certificates gnupg
tmp=$(mktemp -d /var/tmp/nginx-mod.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
fetch() { curl -q -fsSL --proto '=https' --retry 3 --connect-timeout 20 "$1" -o "$2"; }

fetch https://openssl-library.org/source/ ssl.html
n=nginx-1.31.11.tar.gz
s=$(grep -Eo 'openssl-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz' ssl.html | sort -Vu | tail -1)
nv=${n#nginx-}
nv=${nv%.tar.gz}
sv=${s%.tar.gz}
echo "Сборка nginx $nv + $sv"
fetch "https://nginx.org/download/$n" "$n"
echo "70a9423c0adb82c6092ce2aed7b724c0fb5a50ca15749b1be36f5d76eb19915e  $n" | sha256sum -c -
fetch "https://nginx.org/download/$n.asc" "$n.asc"
export GNUPGHOME="$tmp/keys"
mkdir -m700 "$GNUPGHOME"
fetch https://nginx.org/en/pgp_keys.html keys.html
grep -Eo '/keys/[a-zA-Z0-9_-]+\.key' keys.html | sort -u > keys.list
while read -r key; do
  fetch "https://nginx.org$key" signer.key
  gpg --batch --import signer.key
done < keys.list
gpg --batch --verify "$n.asc" "$n"
url="https://github.com/openssl/openssl/releases/download/$sv/$s"
fetch "$url" "$s"
fetch "$url.sha256" sum
hash=$(grep -Eo '[a-fA-F0-9]{64}' sum)
[[ ${#hash} == 64 ]] || die 'Ошибка SHA256'
echo "$hash  $s" | sha256sum -c -
tar xzf "$s"
tar xzf "$n"
cd "nginx-$nv"
prefix=/usr/share/nginx
user=www-data
group=www-data
perlpath=/usr/local/lib/nginx-mod/$nv-$sv-${BUILD_ID:?}-$VERSION_ID/perl
./configure --with-openssl-opt=no-shared --with-pcre-jit --with-file-aio \
  --with-select_module --with-poll_module --with-control-api --with-http_json_module \
  --with-http_xslt_module --with-http_image_filter_module --with-http_geoip_module \
  --with-http_flv_module --with-http_mp4_module --with-http_degradation_module \
  --with-http_perl_module --with-perl_modules_path="$perlpath" --with-mail --with-mail_ssl_module \
  --with-stream_geoip_module --with-google_perftools_module --with-cpp_test_module \
  --prefix="$prefix" --sbin-path="$bin" --conf-path="$conf/nginx.conf" \
  --user="$user" --group="$group" --pid-path=/run/nginx.pid --lock-path=/run/nginx.lock \
  --error-log-path=/var/log/nginx/error.log --http-log-path=/var/log/nginx/access.log \
  --http-client-body-temp-path=/var/lib/nginx/body --http-proxy-temp-path=/var/lib/nginx/proxy \
  --http-fastcgi-temp-path=/var/lib/nginx/fastcgi --http-uwsgi-temp-path=/var/lib/nginx/uwsgi \
  --http-scgi-temp-path=/var/lib/nginx/scgi --with-openssl="$tmp/$sv" --with-compat --with-threads \
  --with-http_ssl_module --with-http_v2_module --with-http_v3_module --with-http_realip_module \
  --with-http_stub_status_module --with-http_auth_request_module --with-http_gzip_static_module \
  --with-http_sub_module --with-http_slice_module --with-http_secure_link_module --with-http_dav_module \
  --with-http_addition_module --with-http_gunzip_module --with-http_random_index_module \
  --with-stream --with-stream_ssl_module --with-stream_ssl_preread_module --with-stream_realip_module
make -j"${JOBS:-2}"
readelf -d objs/nginx > dynamic.txt
if grep -Eq 'NEEDED.*lib(ssl|crypto)\.' dynamic.txt; then die 'OpenSSL загружается динамически'; fi
for lib in ssl crypto; do
  test -s "$tmp/$sv/.openssl/lib/lib$lib.a"
  grep -Fq "/lib/lib$lib.a" objs/Makefile
done
root="$tmp/package"
mkdir -p "$root/usr/sbin" "$root$perlpath/auto/nginx" "$root/conf"
cp conf/{mime.types,fastcgi_params,fastcgi.conf,uwsgi_params,scgi_params} "$root/conf/"
install -m755 objs/nginx "$root$bin"
install -m644 objs/src/http/modules/perl/blib/lib/nginx.pm "$root$perlpath/"
install -m755 objs/src/http/modules/perl/blib/arch/auto/nginx/nginx.so "$root$perlpath/auto/nginx/"
cp LICENSE "$out/NGINX-LICENSE"
cp "$tmp/$sv/LICENSE.txt" "$out/OPENSSL-LICENSE"
objs/nginx -V > "$out/build.txt" 2>&1
grep -F "built with OpenSSL ${sv#openssl-}" "$out/build.txt"
ldd objs/nginx | awk '$3 ~ /^\// {print $3}' | while read -r lib; do
  dpkg-query -S "$(readlink -f "$lib")" 2>/dev/null || dpkg-query -S "$lib"
done | cut -d: -f1 | sort -u > "$root/packages"
tar -C "$root" -czf "$out/nginx-$nv-$sv-ubuntu$VERSION_ID-amd64.tar.gz" usr conf packages
