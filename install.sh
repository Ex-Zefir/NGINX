#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "$*" >&2; exit 1; }
mode=${1:-}
if [[ -z $mode ]]; then
  echo '1) Установка с нуля
2) Замена nginx
3) Проверка совместимости без замены'
  read -rp '> ' mode
fi
case $mode in
  1|install) mode=install ;;
  2|replace) mode=replace ;;
  3|check) mode=check ;;
  -h|--help) echo 'sudo bash install.sh [install|replace|check]'; exit ;;
  *) die 'Неизвестный режим' ;;
esac
[[ $EUID == 0 && -d /run/systemd/system && -f /etc/debian_version ]] || die 'Нужны root, Debian/Ubuntu и systemd'
exec 9>/run/nginx-mod.lock
flock -n 9 || die 'Установщик уже работает'
bin=/usr/sbin/nginx
unit=/etc/systemd/system/nginx.service
conf=/etc/nginx
fresh() {
  for f in "$bin" "$unit" "$conf" /usr/local/nginx; do
    [[ ! -e $f && ! -L $f ]] || die "Уже существует $f"
  done
  if command -v nginx || pgrep -x nginx || systemctl cat nginx.service &>/dev/null; then
    die 'Обнаружен nginx. Установка отменена.'
  fi
}
existing() {
  [[ -f $bin && -x $bin && ! -L $bin && -f $conf/nginx.conf ]] || die 'Нестандартные пути nginx'
  local service
  service=$(systemctl show -p ExecStart --value nginx)
  [[ $service == *"path=$bin ;"* && ! $service =~ [[:space:]]-[cp] ]] || die 'Нестандартный запуск nginx'
  "$bin" -t
}
if [[ $mode == install ]]; then fresh; else existing; fi
apt-get update
apt-get install -y --no-install-recommends --no-remove build-essential libxslt1-dev libgd-dev libgeoip-dev libperl-dev libgoogle-perftools-dev libpcre2-dev zlib1g-dev perl curl ca-certificates gnupg
tmp=$(mktemp -d /var/tmp/nginx-mod.XXXXXXXX)
stage=
rollback=0
active=0
cleanup() {
  local rc=$?
  trap - EXIT
  set +e
  if ((rollback)); then
    echo "Откат из $backup" >&2
    if cp -a "$backup/nginx" "$stage" && mv -fT "$stage" "$bin"; then
      if ((active)); then systemctl restart nginx || echo 'Проверьте службу вручную!' >&2; fi
    else
      echo "Ошибка восстановления! Бинарник в $backup" >&2
    fi
  fi
  if [[ -n $stage ]]; then rm -f -- "$stage"; fi
  rm -rf -- "$tmp"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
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
if [[ $mode != install ]]; then
  flags=$("$bin" -V 2>&1)
  [[ $flags == *"--conf-path=/etc/nginx/nginx.conf"* ]] || die 'Нестандартный nginx.conf'
  for opt in prefix user group; do
    if [[ $flags =~ --$opt=([^[:space:]]+) ]]; then printf -v "$opt" %s "${BASH_REMATCH[1]}"; fi
  done
fi
perlpath=/usr/local/lib/nginx-mod/$nv-$sv/perl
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
mkdir -p "$perlpath/auto/nginx"
install -m644 objs/src/http/modules/perl/blib/lib/nginx.pm "$perlpath/"
install -m755 objs/src/http/modules/perl/blib/arch/auto/nginx/nginx.so "$perlpath/auto/nginx/"
version=$(objs/nginx -V 2>&1)
echo "$version"
[[ $version == *"built with OpenSSL ${sv#openssl-}"* ]] || die 'Неожиданная версия OpenSSL'
if [[ $mode == install ]]; then
  fresh
  mkdir -p /var/log/nginx /var/lib/nginx "$prefix"
  mkdir "$conf" "$conf/conf.d" "$conf/sites-available" "$conf/sites-enabled"
  cp conf/{mime.types,fastcgi_params,fastcgi.conf,uwsgi_params,scgi_params} "$conf/"
  cat > "$conf/nginx.conf" <<'CONF'
user www-data;
worker_processes auto;
pid /run/nginx.pid;
events { worker_connections 1024; }
http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    sendfile on;
    include /etc/nginx/conf.d/*.conf;
    include /etc/nginx/sites-enabled/*;
}
CONF
  echo 'server { listen 80 default_server; location / { default_type text/plain; return 200 "nginx-mod OK\n"; } }' > "$conf/conf.d/default.conf"
  objs/nginx -t
    install -m755 objs/nginx "$bin"
  if [[ -n ${GITHUB_WORKSPACE:-} && ${GITHUB_ACTIONS:-} == true ]]; then
    out="$GITHUB_WORKSPACE/dist"
    mkdir -p "$out"
    cp LICENSE "$out/NGINX-LICENSE"
    cp "$tmp/$sv/LICENSE.txt" "$out/OPENSSL-LICENSE"
    echo "$version" > "$out/build.txt"
    tar -C / -czf "$out/nginx-$nv-$sv-ubuntu24.04-amd64.tar.gz" usr/sbin/nginx "${perlpath#/}"
  fi
  cat > "$unit" <<'UNIT'
[Unit]
Description=nginx-mod
After=network.target
[Service]
Type=forking
PIDFile=/run/nginx.pid
ExecStartPre=/usr/sbin/nginx -t
ExecStart=/usr/sbin/nginx
ExecReload=/usr/sbin/nginx -s reload
KillSignal=SIGQUIT
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable --now nginx
else
  existing
  [[ -d /var/lib/nginx ]] || die 'Нет /var/lib/nginx'
  objs/nginx -t
  if [[ $mode == check ]]; then echo 'Конфигурация прошла проверку'; exit 0; fi
  state=$(systemctl show -p ActiveState --value nginx)
  case $state in
    active) active=1 ;;
    inactive) if pgrep -x nginx; then die 'nginx работает вне systemd'; fi ;;
    *) die "Состояние службы $state" ;;
  esac
  backup=$(mktemp -d /var/backups/nginx-mod.XXXXXXXX)
  echo "Резервная копия $backup"
  cp -a "$bin" "$backup/nginx"
  tar -C /etc -czf "$backup/config.tar.gz" nginx
  stage=$(mktemp /usr/sbin/.nginx-mod.XXXXXXXX)
  install -m755 objs/nginx "$stage"
  rollback=1
  mv -fT "$stage" "$bin"
  "$bin" -t
  if ((active)); then
    systemctl restart nginx
    sleep 2
    systemctl is-active --quiet nginx
    pid=$(systemctl show -p MainPID --value nginx)
    [[ /proc/$pid/exe -ef $bin ]] || die 'Запущен другой бинарник'
  fi
  rollback=0
fi
echo 'Готово'
