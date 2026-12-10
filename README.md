# Playbook: ClickHouse + Vector + Lighthouse

Ansible-плейбук для развёртывания стека сбора и визуализации логов:

- **ClickHouse** — хранение логов (создаётся база `logs`);
- **Vector** — сбор и доставка логов в ClickHouse;
- **Nginx + Lighthouse** — веб-интерфейс для просмотра логов из ClickHouse.

## Состав

| Play | Группа хостов | Что делает |
|---|---|---|
| Install Nginx | `lighthouse` | Устанавливает Nginx из репозитория apt, раскладывает основной конфиг |
| Install Clickhouse | `clickhouse` | Скачивает deb-пакеты ClickHouse, устанавливает, настраивает `listen_host`, создаёт БД `logs` |
| Install Vector | `vector` | Создает пользователя и каталоги, скачивает архив с GitHub, разворачивает systemd-unit и конфиг |
| Install Lighthouse | `lighthouse` | Скачивает исходники Lighthouse, раскладывает в `/var/www/lighthouse`, разворачивает конфиг Nginx и `variables.py` |

## Требования

- Ansible 2.10+ ;
- Управляемые узлы: Debian/Ubuntu (пакеты ставятся через `apt`);
- На управляемых узлах — sudo (у большинства задач `become: true`);
- В inventory должны быть определены группы: `clickhouse`, `vector`, `lighthouse`.

## Структура каталога

```
playbook/
├── site.yml                          # основной плейбук
├── inventory/                        # inventory-файл (группы: clickhouse, vector, lighthouse)
└── templates/
    ├── nginx/
    │   └── nginx.conf.j2             # основной конфиг Nginx
    ├── lighthouse/
    │   ├── lighthouse.conf.j2        # конфиг Nginx для Lighthouse
    │   └── variables.py.j2           # настройки Lighthouse (адрес и порт ClickHouse)
    └── vector/
        ├── vector.service.j2         # systemd-unit Vector
        └── vector.toml.j2            # конфигурация Vector
```

## Переменные

Переменные заданы в `group_vars/` по группам хостов.

### `group_vars/clickhouse`

| Переменная | Значение по умолчанию | Описание |
|---|---|---|
| `clickhouse_version` | `"22.3.3.44"` | Версия устанавливаемых пакетов |
| `clickhouse_packages` | `clickhouse-common-static`, `clickhouse-client`, `clickhouse-server` | Список deb-пакетов |
| `clickhouse_url` | `https://packages.clickhouse.com/deb/pool/main/c/...` | Шаблон URL скачивания пакета (суффикс `amd64` для `common-static`, иначе `all`) |
| `clickhouse_config_dest` | `/etc/clickhouse-server/config.d/listen.xml` | Куда кладётся конфиг с `listen_host` |

### `group_vars/lighthouse`

| Переменная | Значение по умолчанию | Описание |
|---|---|---|
| `lighthouse_url` | `https://github.com/VKCOM/lighthouse/archive/refs/heads/master.tar.gz` | Адрес архива исходников |
| `lighthouse_path` | `/var/www/lighthouse` | Каталог установки (владелец `www-data`) |
| `lighthouse_port` | `8080` | Порт веб-интерфейса |
| `nginx_config_src` | `templates/lighthouse/lighthouse.conf.j2` | Шаблон конфига для веб-сервиса |
| `nginx_config_dest` | `/etc/nginx/conf.d/lighthouse.conf` | Куда кладётся конфиг для веб-сервиса |
| `lighthouse_config_src` | `templates/lighthouse/variables.py.j2` | Шаблон настроек приложения |
| `lighthouse_config_dest` | `{{ lighthouse_path }}/app/variables.py` | Куда кладутся настройки приложения |

### `group_vars/nginx`

| Переменная | Значение по умолчанию | Описание |
|---|---|---|
| `nginx_config_src` | `templates/nginx/nginx.conf.j2` | Шаблон основного конфига Nginx |
| `nginx_config_dest` | `/etc/nginx/nginx.conf` | Куда кладётся основной конфиг |

### `group_vars/vector`

| Переменная | Значение по умолчанию | Описание |
|---|---|---|
| `vector_version` | `"0.44.0"` | Версия Vector |
| `vector_url` | `https://github.com/vectordotdev/vector/releases/...` | Адрес дистрибутива |
| `vector_install_dir` | `/opt/vector` | Каталог распаковки (владелец `vector`) |
| `vector_config_dir` | `/etc/vector` | Каталог конфигурации `vector.toml` |

## Запуск

```bash
# Полный прогон
ansible-playbook -i inventory/prod.yml site.yml

# Только ClickHouse
ansible-playbook -i inventory/prod.yml site.yml --tags clickhouse

# Только Vector
ansible-playbook -i inventory/prod.yml site.yml --tags vector

# Только Lighthouse и Nginx
ansible-playbook -i inventory/prod.yml site.yml --tags lighthouse,nginx
```

## Теги

| Тег | Назначение |
|---|---|
| `nginx` | Весь плей установки Nginx |
| `clickhouse` | Весь плей ClickHouse |
| `vector` | Весь плей Vector |
| `lighthouse` | Весь плей Lighthouse |
| `download` | Только скачивание пакетов и дистрибутивов |
| `config` | Только конфигурация (шаблоны Nginx, Vector) |

## Логика выполнения

### ClickHouse

1. Пакеты скачиваются в текущий каталог на целевой машине (таг `download`) и устанавливаются через `apt` с параметром `deb`.
2. Дополнительно в `/etc/clickhouse-server/config.d/listen.xml` кладётся конфиг с `<listen_host>0.0.0.0</listen_host>` — ClickHouse начинает слушать все интерфейсы.
3. `meta: flush_handlers` гарантирует, что сервер уже перезапущен, прежде чем идти дальше.
4. `wait_for` дожидается доступности порта `127.0.0.1:9000` (таймаут 60 секунд).
5. Создаётся база `logs`: команда считается успешной при `rc=0` - база создана, `rc=82` - база уже существует, при `rc=0` - еще считается **изменённой** — это делает плейбук идемпотентным.
6. Сервис `clickhouse-server` включается в автозагрузку.

### Vector

1. Создаётся системный пользователь `vector`.
2. Создаются каталоги `vector_install_dir` и `vector_config_dir`.
3. Дистрибутив скачивается во временный каталог, распаковывается в `/opt/vector`, бинарник линкуется в `/usr/local/bin/vector`.
4. Из шаблонов разворачиваются systemd-unit и конфиг `vector.toml`; изменения вызывают перезапуск сервиса.
5. Сервис включается в автозагрузку.

### Nginx и Lighthouse

1. Nginx ставится из apt, основной конфиг кладётся из шаблона `nginx.conf.j2`.
2. Lighthouse скачивается архивом с GitHub, распаковывается и раскладывается в `/var/www/lighthouse` с владельцем `www-data`.
3. Разворачиваются конфиги `lighthouse.conf.j2` и `variables.py`.
4. Любое изменение конфигов вызывает перезапуск Nginx.

