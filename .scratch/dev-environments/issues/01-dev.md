# Реализовать Dev Environments
Status: ready-for-agent
Type: task

Границы проверок по заданию пользователя — ss, reconciliation на Incus devices,
TOML, IPC v1 и CLI, режим лаунчера, транзакция установки, Incus 7.8 с loopback.
## Comments
Рабочее дерево исходно чистое. Quickshell 0.3.2, linger выключен.

Реализовано в daemon/dev и launcher/dev. Проверены Go, QML, CLI,
установщик и реальный Incus 7.8. Тесты loopback IPv4/IPv6, восстановления
после рестарта, конфликта и удаления устройств прошли.

Пользователь подтвердил установку и linger. Установлены оба user unit,
включён linger. Пользовательский менеджер текущей сессии запущен до получения
группы incus-admin. До следующей загрузки daemon работает в отдельном
daevox-dev-session.scope с действующими группами пользователя. В установленной
оболочке проверены launcher dev, видимость порта, HTTP через localhost и
автоматическая очистка. Устройства после проверки — только docker-socket.
