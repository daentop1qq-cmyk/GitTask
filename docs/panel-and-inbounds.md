# Деплой на сервере

Порядок: подготовка VPS → панель 3X-UI → inbound VLESS+REALITY →
Hysteria2 официальным сервером → проверка с телефона/ПК.

## 1. Подготовка VPS

```bash
git clone <этот репозиторий> /opt/gitask && cd /opt/gitask
sudo bash server/prepare.sh
```

Что внутри — см. шапку `server/prepare.sh`. Панель при этом не ставится.

## 2. Панель 3X-UI

Официальный установщик (проверить при желании, что качаешь):

```bash
bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh)
```

Установщик сам сгенерирует логин/пароль/порт/веб-путь — **сохрани их**.

> Наш сервер — Ubuntu 26.04 (см. `docs/server-selection-ekb.md`). Если
> установщик панели заявит, что ОС не поддерживается / не найдёт пакетный
> менеджер, не ломай сервер руками: в панели Aeza переустанови ОС на
> Ubuntu 24.04 LTS и повтори шаги 1–2. `server/prepare.sh` от версии Ubuntu
> не зависит.
Порт панели в ufw не открыт: доступ только по SSH-туннелю с домашнего ПК:

```bash
ssh -L <PANEL_PORT>:127.0.0.1:<PANEL_PORT> root@<SERVER_IP>
# затем: http://localhost:<PANEL_PORT>/<PANEL_PATH>/
```

В панели: поменять пароль на стойкий, включить 2FA, если предложит.

## 3. Inbound VLESS + REALITY (основной профиль)

Создать inbound со следующими полями (названия могут слегка отличаться
в разных версиях панели):

| Поле | Значение |
|---|---|
| Remark | `REALITY` (или «Финляндия · REALITY») |
| Protocol | VLESS |
| Порт | **443**, Listen IP — оставить пустым (все интерфейсы) |
| Transport | TCP |
| Flow | `xtls-rprx-vision` |
| Security | REALITY |
| Dest / Target | `www.microsoft.com:443` (реальный сайт с TLS 1.3 и HTTP/2) |
| ServerNames / SNI | `www.microsoft.com` |
| Ключи REALITY | сгенерировать кнопкой в панели (privateKey не светить) |
| ShortId | сгенерировать (несколько штук допустимо) |
| Fingerprint (uTLS) | `chrome` |

Клиенты (отдельный UUID на каждое устройство!):

- `android-phone` — UUID 1 для телефона
- `windows-pc` — UUID 2 для ПК

Проверка: «Поделиться»/QR/ссылка подписки → импорт в клиент → тест.

⚠️ Перед обновлением Xray-core в панели сверяй совместимость версий
ядра и клиентов: REALITY чувствителен к полному набору key-exchange.
Не обновлять всё вслепую в один вечер — сначала один клиент на тесте.

## 4. Hysteria2 (запасной быстрый профиль, UDP 443)

Отдельно от панели — официальным сервером (у него свой Salamander/Brutal,
встроенная реализация в Xray ведёт себя иначе):

```bash
bash <(curl -Ls https://raw.githubusercontent.com/apernet/hysteria/master/scripts/install_server.sh)
cp server/hysteria2/config.example.yaml /etc/hysteria/config.yaml
# заменить REPLACE_* на openssl rand -base64 32 (два разных секрета)
chmod 600 /etc/hysteria/config.yaml
# без домена — самоподписанный сертификат на IP (команда в шапке примера):
# ...
systemctl enable --now hysteria-server
journalctl -u hysteria-server -f
```

Клиенту для Hysteria2 нужны: адрес сервера, порт 443, auth password,
obfs (Salamander) password, SNI = IP сервера, pinSHA256 сертификата,
и разумные up/down (Brutal) под реальную скорость канала.

## 5. Проверка

1. С домашнего Wi-Fi (Windows): оба профиля, speedtest, видео 5 минут.
2. С мобильного интернета (Android): оба профиля; отдельно зафиксируй,
   работает ли мобильная сеть вообще в режиме «белых списков»
   (если нет — ни один протокол не поможет, это не поломка сервера).
3. Вечером в час пик: повторный прогон.
4. Симптом «подключилось, замерло после первых килобайт» на всех
   профилях/сетях = плохой диапазон IP → пересоздать сервер (новый IP)
   или локацию; на почасой аренде это бесплатно почти.
