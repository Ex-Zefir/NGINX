# nginx-mod

**nginx 1.31.11 · статический OpenSSL · все штатные модули**

[Релизы](../../releases) · [Сборки](../../actions/workflows/release.yml)

Скрипт собирает nginx на Debian или Ubuntu с systemd. Версия nginx фиксирована. OpenSSL выбирается при сборке по старшему числовому релизу с openssl-library.org. Проверяются SHA-256 обоих архивов и подпись nginx ключами с nginx.org. Системный OpenSSL остаётся на месте. Остальные библиотеки могут быть динамическими.

Включены HTTP/2, HTTP/3, SSL, stream, mail, JSON, GeoIP, XSLT, Image Filter, Perl, Google Perftools и другие модули исходного дистрибутива. Сторонние расширения не входят. HTTPS и QUIC требуют настройки сертификатов и портов.

## Установка

Скачайте install.sh в [Releases](../../releases) или клонируйте репозиторий с авторизацией. Запуск без параметров открывает меню.

    sudo bash install.sh

| Команда | Действие |
| --- | --- |
| sudo bash install.sh install | Чистая установка с nginx.service и тестовым сайтом на порту 80 |
| sudo bash install.sh check | Сборка и проверка текущего nginx.conf без смены бинарника |
| sudo bash install.sh replace | Проверка, резервная копия, замена и перезапуск активной службы |

Все режимы устанавливают зависимости через apt и вспомогательные файлы Perl в /usr/local/lib/nginx-mod. Для небольшого сервера используйте sudo env JOBS=1 bash install.sh replace.

## Замена и откат

Поддерживается стандартная служба nginx с /usr/sbin/nginx, /etc/nginx/nginx.conf и /var/lib/nginx. Сделайте снимок сервера. Не меняйте конфигурацию параллельно. При ошибке nginx -t замена прекращается. Динамические модули другой версии могут потребовать пересборки. Не удаляйте load_module ради прохождения проверки.

Установщик сохраняет /etc/nginx и unit на месте. В /var/backups/nginx-mod.* остаются старый бинарник и архив конфигурации без внешних целей символьных ссылок. Возможен краткий перерыв. При ошибке перезапуска скрипт пытается вернуть предыдущий бинарник. Проверьте сайты и TLS после замены. Обновление пакета nginx может перезаписать сборку.

Для ручного отката подставьте каталог из вывода установщика. Если служба была остановлена, пропустите restart.

    backup=/var/backups/nginx-mod.XXXXXXXX
    sudo "$backup/nginx" -t &&
    sudo cp -a "$backup/nginx" /usr/sbin/.nginx-restore &&
    sudo mv -fT /usr/sbin/.nginx-restore /usr/sbin/nginx &&
    sudo systemctl restart nginx

## Автосборка

Изменение install.sh или release.yml в main либо ручной запуск Actions → Release запускает сборку Ubuntu 24.04 amd64. До публикации проверяются статические архивы OpenSSL, отсутствие прямых зависимостей ELF от libssl и libcrypto, HTTP и сохранность конфигурации при повторной установке.

Релиз включает tar.gz с nginx и файлами Perl, лицензии, build.txt, install.sh и SHA256SUMS. Архив рассчитан на совместимые системные библиотеки Ubuntu 24.04. Не распаковывайте его поверх рабочего сервера. Установщик компилирует код из исходников и может выбрать более новый OpenSSL, чем в архиве.
