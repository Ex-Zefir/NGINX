![NGINX — готовые сборки для Ubuntu 24.04 и 26.04, amd64, статический OpenSSL](docs/images/cover.svg)

<div align="center">

[![Сборка и тесты](https://github.com/Ex-Zefir/NGINX/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/Ex-Zefir/NGINX/actions/workflows/release.yml)

**[Скачать релиз](https://github.com/Ex-Zefir/NGINX/releases/latest) · [Код установщика](install.sh) · [История сборок](https://github.com/Ex-Zefir/NGINX/actions) · [Сообщить о проблеме](https://github.com/Ex-Zefir/NGINX/issues)**

</div>

**NGINX 1.31.11 для Ubuntu** — независимая сборка Ex-Zefir со статически встроенным OpenSSL, HTTP/2, HTTP/3, QUIC и Stream. Установщик выбирает архив под версию Ubuntu, проверяет SHA-256 и устанавливает готовый бинарник. Компилятор на сервере не нужен.

## Быстрый старт

Для **Ubuntu 24.04 или 26.04 LTS**, архитектуры **amd64** и **systemd**. Запустите в интерактивном терминале с правами `sudo`.

```bash
curl -fsSL https://raw.githubusercontent.com/Ex-Zefir/NGINX/main/install.sh | sudo bash
```

> [!IMPORTANT]
> Если nginx уже обслуживает сайты, сначала выберите **3**. Дождитесь сообщения `Конфигурация прошла проверку`. Для замены запустите меню ещё раз и выберите **2**. Работающая служба перезапустится с кратким перерывом.

![Меню install.sh. На действующем сервере сначала выберите 3 — проверка совместимости](docs/images/menu.svg)

| Состояние сервера | Пункт | Результат |
| --- | --- | --- |
| nginx ещё нет | **1** · `install` | Создаёт конфигурацию и службу, включает автозапуск |
| nginx установлен | **3** · `check` | Проверяет текущий конфиг старым и новым nginx без замены и перезапуска |
| Проверка прошла | **2** · `replace` | Сохраняет копию, меняет бинарник, проверяет запуск активной службы |

Команда выше запускает код из ветки `main` с правами root. Для предварительного просмотра используйте [загрузку в файл](#download).

**Содержание** · [Требования](#requirements) · [Установка](#install) · [Замена](#replace) · [Проверка](#verify) · [Откат](#rollback) · [Ошибки](#troubleshooting) · [Состав и сборка](#build)

<a id="requirements"></a>
## Перед запуском

```bash
. /etc/os-release
echo "$ID $VERSION_ID"
dpkg --print-architecture
ps -p 1 -o comm=
```

Ожидаемый результат — `ubuntu 24.04` или `ubuntu 26.04`, затем `amd64` и `systemd`. ARM64, Debian и другие версии Ubuntu установщик не поддерживает.

- Нужен доступ к GitHub, а при нехватке библиотек — к репозиториям Ubuntu через APT.
- Если нет `curl`, выполните `sudo apt-get update && sudo apt-get install -y curl ca-certificates`.
- Для меню нужен терминал `/dev/tty`. В автоматизации укажите режим явно. Если вы уже работаете под root, можно убрать `sudo`.
- Режим `check` может установить зависимости, добавить файлы Perl и создать рабочие каталоги или журналы. Бинарник и действующий `nginx.conf` он не заменяет.

<a id="download"></a>
<details>
<summary><strong>Как скачать и проверить установщик перед запуском</strong></summary>

Выполните в пустом каталоге. Блок скачивает скрипт из опубликованного релиза и сверяет его с контрольной суммой из того же источника.

```bash
base=https://github.com/Ex-Zefir/NGINX/releases/latest/download
curl -fsSL "$base/install.sh" -o install.sh &&
curl -fsSL "$base/SHA256SUMS" -o SHA256SUMS &&
awk '$2 == "install.sh" {print $1 "  install.sh"}' SHA256SUMS | sha256sum -c -
```

Продолжайте только после успешной проверки. Изучите файл и выберите режим.

```bash
less install.sh
sudo bash install.sh
```

SHA-256 помогает обнаружить повреждение или несовпадение файлов. Сам установщик при запуске всегда запрашивает последний релиз, даже если скрипт сохранён ранее.

</details>

<a id="install"></a>
## Установка с нуля

Убедитесь, что порт TCP 80 свободен. Если команда выводит слушающий процесс, определите, кому он принадлежит.

```bash
sudo ss -ltnp 'sport = :80'
```

Запустите установку без меню.

```bash
curl -fsSL https://raw.githubusercontent.com/Ex-Zefir/NGINX/main/install.sh | sudo bash -s -- install
```

Проверьте службу и тестовую страницу.

```bash
sudo systemctl is-active nginx
curl -fsS http://127.0.0.1/
```

Ожидаются `active` и `nginx-mod OK`. Это ответ тестового сайта из `/etc/nginx/conf.d/default.conf`. Перед открытием сервера для пользователей настройте свой сайт. HTTPS и HTTP/3 требуют отдельной настройки сертификатов, слушающих портов и сетевого доступа.

<details>
<summary><strong>Пример первого сайта и проверка без изменения DNS</strong></summary>

После чистой установки создайте новый файл `/etc/nginx/conf.d/example.conf` через `sudoedit`. Замените `example.com` своим доменом.

```nginx
server {
    listen 80;
    server_name example.com;

    location / {
        default_type text/plain;
        return 200 "Hello from NGINX\n";
    }
}
```

```bash
sudo /usr/sbin/nginx -t && sudo systemctl reload nginx
curl -fsS -H 'Host: example.com' http://127.0.0.1/
```

Используйте тот же домен в заголовке `Host`. Ответ `Hello from NGINX` означает, что запрос попал в новый виртуальный хост. Тестовый `default.conf` продолжит отвечать на запросы с неизвестными именами, пока вы его не измените.

</details>

<a id="replace"></a>
## Замена и обновление nginx

Подходит для перехода с пакетного nginx и для обновления предыдущей сборки Ex-Zefir. Установщик ожидает обычный файл `/usr/sbin/nginx`, конфиг `/etc/nginx/nginx.conf` и прямой запуск через `nginx.service`. Явный аргумент `-c /etc/nginx/nginx.conf` поддерживается. Для нестандартного префикса, Docker или панели со своей сборкой сначала проверьте схему запуска.

![Проверка конфигурации, резервная копия, замена бинарника и контроль службы. При ошибке запуска выполняется попытка отката](docs/images/replace.svg)

### 1. Проверьте текущую службу

Сделайте снимок сервера. Сохраните отдельно сертификаты и конфиги за пределами `/etc/nginx`. На время замены приостановите другие обновления и правки конфигурации.

```bash
sudo systemctl show nginx -p ExecStart -p MainPID -p ActiveState --no-pager
sudo /usr/sbin/nginx -V
sudo /usr/sbin/nginx -t
```

### 2. Проверьте совместимость с новым бинарником

```bash
curl -fsSL https://raw.githubusercontent.com/Ex-Zefir/NGINX/main/install.sh | sudo bash -s -- check
```

Если появился `[emerg]` или `test failed`, остановитесь и [разберите ошибку](#troubleshooting). Успешный `nginx -t` проверяет конфигурацию, но не гарантирует доступность приложений за прокси.

### 3. Выполните замену

```bash
curl -fsSL https://raw.githubusercontent.com/Ex-Zefir/NGINX/main/install.sh | sudo bash -s -- replace
```

Сохраните путь из строки **«Резервная копия»**. Установщик повторит проверку, сохранит старый nginx и конфигурацию, затем заменит бинарник. Для активной службы он проверит перезапуск, статус и исполняемый файл основного процесса. Остановленная служба останется остановленной.

> [!NOTE]
> **Переход с динамического Stream.** Если старый nginx собран с `--with-stream=dynamic`, а в основном `nginx.conf` есть отдельная строка `load_module modules/ngx_stream_module.so;`, новый nginx уже содержит этот модуль. В режиме `check` скрипт проверяет временную копию. При `replace` он комментирует эту строку после успешной проверки. Блок `stream {}` и подключаемые файлы сохраняются. Другие пути загрузки и директивы в `include` автоматически не исправляются.

> [!WARNING]
> Пакетный менеджер может перезаписать `/usr/sbin/nginx` при обновлении пакета nginx. После обновлений ОС сверяйте `nginx -V`. Чтобы обновить встроенный OpenSSL, установите релиз с нужной версией через `check` и `replace`.

<a id="verify"></a>
## Проверка после установки

```bash
sudo /usr/sbin/nginx -t
sudo /usr/sbin/nginx -V 2>&1 | head -n 4
sudo systemctl status nginx --no-pager
ldd /usr/sbin/nginx
```

Сверьте строки `nginx version` и `built with OpenSSL` с файлом `build-24.04.txt` или `build-26.04.txt` из релиза. В выводе `ldd` не должно быть `not found`. Проверьте реальные сайты, сертификаты, проксируемые приложения и TCP/UDP-сервисы, которыми пользуетесь.

| Путь | Назначение |
| --- | --- |
| `/usr/sbin/nginx` | Основной бинарник |
| `/etc/nginx/nginx.conf` | Главная конфигурация |
| `/etc/nginx/conf.d/*.conf`, `/etc/nginx/sites-enabled/*` | Подключаемые сайты при чистой установке |
| `/etc/systemd/system/nginx.service` | Служба при чистой установке. При замене сохраняется существующий unit |
| `/var/log/nginx/` | Журналы по умолчанию |
| `/usr/local/lib/nginx-mod/` | Файлы Perl по версиям сборки |
| `/var/backups/nginx-mod.*` | Отдельная резервная копия для каждой замены |

<a id="rollback"></a>
## Откат

Если после начала замены проверка или перезапуск завершается ошибкой, скрипт пытается вернуть старый бинарник, восстановить изменённый им `nginx.conf` и запустить ранее активную службу. После такого отката проверьте статус и журналы. При чистой установке резервная копия не создаётся.

<details>
<summary><strong>Ручной возврат к предыдущему бинарнику</strong></summary>

**1. Найдите нужную копию.** Сверьте дату и версию. В каталоге находятся `nginx`, архив `config.tar.gz` и, если скрипт менял загрузку Stream, отдельный `nginx.conf`. Архив не включает содержимое внешних целей символьных ссылок.

```bash
sudo ls -ldt /var/backups/nginx-mod.*
```

**2. Подставьте реальный путь** вместо примера и работайте в одном терминале. Проверьте состав копии. Если после обновления конфигурация менялась, сохраните новые правки отдельно и сопоставьте их со старой версией.

```bash
backup=/var/backups/nginx-mod.XXXXXXXX
sudo "$backup/nginx" -v
sudo tar -tzf "$backup/config.tar.gz" | head
sudo ls -l "$backup"
```

**3. Только при наличии отдельного `nginx.conf`** проверьте различия. Если появились другие правки, сначала согласуйте их с сохранённой версией.

```bash
sudo diff -u "$backup/nginx.conf" /etc/nginx/nginx.conf
```

**4. Проверьте и верните файлы.** Блок ниже подходит, если вы согласны восстановить отдельный `nginx.conf` из копии при его наличии. Он сохраняет текущее состояние в новом каталоге и проверяет старый nginx до замены. Выполняйте в окно обслуживания.

```bash
sudo bash -s -- "$backup" <<'ROLLBACK'
set -eu
backup=$1
test -x "$backup/nginx"
conf=/etc/nginx/nginx.conf
save=$(mktemp -d /var/backups/nginx-before-rollback.XXXXXXXX)
echo "Каталог для сохранения текущего состояния — $save"
cp -a /usr/sbin/nginx "$save/nginx"
cp -a "$conf" "$save/nginx.conf"
stage=$(mktemp /usr/sbin/.nginx-restore.XXXXXXXX)
cp -a "$backup/nginx" "$stage"
if [ -f "$backup/nginx.conf" ]; then
    preview=$(mktemp /etc/nginx/.restore.XXXXXXXX)
    trap 'rm -f -- "$preview"' EXIT
    cp -a "$backup/nginx.conf" "$preview"
    "$backup/nginx" -t -c "$preview"
    mv -fT "$preview" "$conf"
else
    "$backup/nginx" -t -c "$conf"
fi
mv -fT "$stage" /usr/sbin/nginx
/usr/sbin/nginx -t -c "$conf"
ROLLBACK
```

**5. Только после успешной проверки** перезапустите ранее работавшую службу. Если служба была остановлена, пропустите этот шаг. Ручной возврат не выполняет автоматический откат при ошибке.

```bash
sudo systemctl restart nginx
sudo systemctl status nginx --no-pager
```

</details>

<a id="troubleshooting"></a>
## Если что-то пошло не так

| Сообщение или симптом | Что проверить |
| --- | --- |
| `Уже существует /etc/nginx` | Проверьте, остались ли настройки от старой установки. При действующем nginx выберите `check`. Сохраните конфиги перед любыми изменениями. |
| `Нестандартные пути nginx` | Сравните `command -v nginx` и `systemctl cat nginx` с ожидаемыми путями. |
| `module "ngx_stream_module" is already loaded` | Проверьте место загрузки. Установщик обрабатывает только описанную выше строку в основном файле. Старой сборке она может быть нужна. |
| `module is not binary compatible` или `unknown directive` | Сверьте модули в `nginx -V` и файле `build-*.txt`. Сторонний модуль может потребовать пересборки. |
| `bind() failed` | Проверьте занятые порты через `sudo ss -ltnup`. |
| Ошибка SHA-256 | Прервите установку. Сверьте архив с `SHA256SUMS` одного релиза и повторите загрузку. |
| Служба не запускается | Проверьте `nginx -t`, журнал systemd и путь к резервной копии. |

```bash
sudo journalctl -u nginx -n 60 --no-pager
sudo tail -n 40 /var/log/nginx/error.log
sudo grep -RnsE '^[[:space:]]*load_module' /etc/nginx
```

Для [сообщения об ошибке](https://github.com/Ex-Zefir/NGINX/issues) укажите версию Ubuntu, архитектуру, выбранный режим и точный текст ошибки. Перед публикацией удалите токены, пароли и приватные данные. Не прикладывайте закрытые ключи.

<a id="build"></a>
## Состав и сборка

| Компонент | Особенности |
| --- | --- |
| nginx | Версия **1.31.11** закреплена в [build.sh](build.sh) |
| OpenSSL | Встроен статически. Версия выбирается во время сборки и указана в каждом релизе |
| HTTP | SSL, HTTP/2, HTTP/3, Real IP, Auth Request, Stub Status, Slice, Gzip Static и другие штатные модули |
| Прокси и почта | Stream, SSL Preread, Stream Real IP, Mail и Mail SSL |
| Дополнительно | GeoIP, XSLT, Image Filter, Perl, JSON, PCRE JIT, потоки и файловый AIO |

Основной файл — `/usr/sbin/nginx`. Для работы нужны системные библиотеки и файлы Perl. Копирования одного бинарника на другой сервер недостаточно. Полные параметры доступны через `nginx -V` и в файлах `build-*.txt`.

<details>
<summary><strong>Как устроены релизы и как собрать архив самостоятельно</strong></summary>

[GitHub Actions](.github/workflows/release.yml) запускается при изменении `build.sh`, `install.sh` или workflow в `main`, а также вручную через [Actions → Release](https://github.com/Ex-Zefir/NGINX/actions/workflows/release.yml). Сам выход нового OpenSSL сборку не запускает.

1. Для каждой Ubuntu отдельно скачиваются исходники [nginx](https://nginx.org/en/download.html) и [OpenSSL](https://openssl-library.org/source/). Скрипт проверяет контрольные суммы и PGP-подпись nginx.
2. Сборка проверяет статическую линковку OpenSSL, чистую установку, режимы `check` и `replace`, HTTP-ответ и сохранность конфигурации.
3. На Ubuntu 26.04 дополнительно проверяется переход с пакетного nginx с динамическим Stream, включая откат после ошибки запуска и ответ TCP-сервиса.
4. После успешных тестов публикуются два архива, `install.sh`, `SHA256SUMS`, параметры обеих сборок и лицензии nginx и OpenSSL.

Для самостоятельной сборки используйте отдельную машину с целевой версией Ubuntu amd64 и установленным Git. Скрипт устанавливает инструменты разработки через APT и записывает результат в `dist/`.

```bash
git clone https://github.com/Ex-Zefir/NGINX.git
cd NGINX
sudo env BUILD_ID="$(date -u +%Y%m%d%H%M%S)" JOBS=2 bash build.sh
ls -lh dist/
```

Сборка архива сама по себе не устанавливает nginx. Контрольные суммы для публикации формирует workflow. Не распаковывайте архив поверх действующего сервера.

</details>
