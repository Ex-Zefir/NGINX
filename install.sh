#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "$*" >&2; exit 1; }
mode=${1:-}
if [[ -z $mode ]]; then
  echo '1) Установка с нуля
2) Замена nginx
3) Проверка совместимости без замены'
  read -rp '> ' mode </dev/tty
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
service_args() {
  local service=$1 args
  test_args=()
  [[ $service == *"path=$bin ;"* && $service != *"} {"* ]] ||
    die 'Ожидался запуск /usr/sbin/nginx через nginx.service. Проверьте systemctl show nginx -p ExecStart.'
  args=${service#*argv[]=}
  args=${args%% ; ignore_errors=*}
  case "$args" in
    "$bin -c $conf/nginx.conf"|"$bin -c$conf/nginx.conf")
      test_args=(-c "$conf/nginx.conf") ;;
    *)
      [[ ! $service =~ [[:space:]]-[cp] ]] ||
        die 'Поддерживается только стандартный конфиг -c /etc/nginx/nginx.conf без переопределения префикса -p.' ;;
  esac
}
existing() {
  [[ -f $bin && -x $bin && ! -L $bin && -f $conf/nginx.conf ]] || die 'Нестандартные пути nginx'
  local service
  service=$(systemctl show -p ExecStart --value nginx)
  service_args "$service"
  "$bin" -t "${test_args[@]}"
}
. /etc/os-release
[[ $ID == ubuntu && ( $VERSION_ID == 24.04 || $VERSION_ID == 26.04 ) && $(dpkg --print-architecture) == amd64 ]] || die 'Релиз поддерживает Ubuntu 24.04 и 26.04 amd64'
if [[ $mode == install ]]; then fresh; else existing; fi
tmp=$(mktemp -d /var/tmp/nginx-mod.XXXXXXXX)
stage=
preview=
restore_conf=0
main_conf=$conf/nginx.conf
rollback=0
active=0
cleanup() {
  local rc=$?
  trap - EXIT
  trap "" INT TERM HUP
  set +e
  if ((rollback)); then
    echo "Откат из $backup" >&2
    if ((restore_conf)); then
      if ! cp -a "$backup/nginx.conf" "$preview" || ! mv -fT "$preview" "$main_conf"; then
        echo "Не удалось восстановить $main_conf из $backup/nginx.conf" >&2
        active=0
      fi
    fi
    if cp -a "$backup/nginx" "$stage" && mv -fT "$stage" "$bin"; then
      if ((active)); then systemctl restart nginx || echo 'Проверьте службу вручную!' >&2; fi
    else
      echo "Ошибка восстановления! Бинарник в $backup" >&2
    fi
  fi
  if [[ -n $preview ]]; then rm -f -- "$preview"; fi
  if [[ -n $stage ]]; then rm -f -- "$stage"; fi
  rm -rf -- "$tmp"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
cd "$tmp"
fetch() { curl -q -fsSL --proto '=https' --retry 3 --connect-timeout 20 "$1" -o "$2"; }

base=https://github.com/Ex-Zefir/NGINX/releases
asset() {
  if [[ -n ${NGINX_MOD_TEST_DIR:-} ]]; then
    cp "$NGINX_MOD_TEST_DIR/$1" "$1"
  else
    fetch "$base/latest/download/$1" "$1"
  fi
}
asset SHA256SUMS
file=$(awk -v os="$VERSION_ID" '$2 ~ /^nginx-1\.31\.11-openssl-[0-9]+\.[0-9]+\.[0-9]+-ubuntu(24|26)\.04-amd64\.tar\.gz$/ && index($2, "-ubuntu" os "-amd64.") {print $2}' SHA256SUMS)
[[ -n $file && $file != *$'\n'* ]] || die "В релизе нет единственного архива для Ubuntu $VERSION_ID amd64"
echo "Загрузка $file"
asset "$file"
hash=$(awk -v f="$file" '$2==f {print $1}' SHA256SUMS)
[[ $hash =~ ^[0-9a-f]{64}$ ]] || die 'Ошибка формата SHA256'
echo "$hash  $file" | sha256sum -c -
tar --no-same-owner -xzf "$file"
prefix=/usr/share/nginx
candidate="$tmp/usr/sbin/nginx"
version=${file#nginx-}
version=${version%-ubuntu$VERSION_ID-amd64.tar.gz}
paths=("$tmp/usr/local/lib/nginx-mod/$version"-*/perl)
[[ ${#paths[@]} == 1 && -f ${paths[0]}/nginx.pm && -s packages && -f conf/mime.types ]] || die 'Нужен новый формат архива nginx-mod'
perlpath=${paths[0]#"$tmp"}
test -x "$candidate"
if ! ldd "$candidate" > deps || grep -q 'not found' deps || ! command -v perl >/dev/null; then
  mapfile -t libs < packages
  for lib in "${libs[@]}"; do [[ $lib =~ ^[a-z0-9][a-z0-9.+-]+$ ]] || die 'Ошибка списка зависимостей'; done
  apt-get update
  apt-get install -y --no-install-recommends --no-remove perl "${libs[@]}"
fi
"$candidate" -V
if [[ -e $perlpath ]]; then
  cmp "$tmp$perlpath/nginx.pm" "$perlpath/nginx.pm" &&
    cmp "$tmp$perlpath/auto/nginx/nginx.so" "$perlpath/auto/nginx/nginx.so" ||
    die 'Файлы Perl отличаются. Существующие файлы сохранены.'
else
  mkdir -p "$(dirname "$perlpath")"
  cp -a "$tmp$perlpath" "$perlpath"
fi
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
  "$candidate" -t
  install -m755 "$candidate" "$bin"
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
  if [[ ! -d /var/lib/nginx ]]; then mkdir -m 755 /var/lib/nginx; fi
  # Keep the temporary file beside nginx.conf so relative includes still resolve.
  stream_re='^[[:blank:]]*load_module[[:blank:]]+modules/ngx_stream_module\.so[[:blank:]]*;[[:blank:]]*(#.*)?$'
  if grep -Eq "$stream_re" "$main_conf" && "$bin" -V 2>&1 | grep -w -- '--with-stream=dynamic' >/dev/null; then
    [[ ! -L $main_conf && $(stat -c %h "$main_conf") == 1 ]] || die 'nginx.conf связан с другим файлом. Автозамена отключена.'
    "$candidate" -V 2>&1 | grep -Eq -- '(^|[[:space:]])--with-stream([[:space:]]|$)' || die 'Встроенный stream не найден'
    echo 'В новой сборке stream встроен. При замене будет закомментирована только загрузка modules/ngx_stream_module.so в nginx.conf.'
    cp -a "$main_conf" "$tmp/original.conf"
    preview=$(mktemp "$conf/.nginx-mod.XXXXXXXX")
    cp -a "$tmp/original.conf" "$preview"
    sed -E "\|$stream_re|s/^/# /" "$tmp/original.conf" > "$preview"
    "$candidate" -t -c "$preview"
  else
    "$candidate" -t "${test_args[@]}"
  fi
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
  install -m755 "$candidate" "$stage"
  if [[ -n $preview ]]; then
    cmp -s "$tmp/original.conf" "$main_conf" || die 'nginx.conf изменился во время проверки. Повторите запуск.'
    cp -a "$tmp/original.conf" "$backup/nginx.conf"
  fi
  rollback=1
  if [[ -n $preview ]]; then
    restore_conf=1
    mv -fT "$preview" "$main_conf"
  fi
  mv -fT "$stage" "$bin"
  "$bin" -t "${test_args[@]}"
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
