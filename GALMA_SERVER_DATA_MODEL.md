# Galma Club — целевая серверная модель данных и API-контракт

Дата: 2026-12-10  
Рабочая ветка: `cleanup/pre-server-audit`  
Назначение: backend-agnostic спецификация для следующего этапа. Это проектная модель, не описание уже работающего сервера.

## 1. Решения, которые фиксируем сейчас

1. Сервер — источник истины для идентичности, ролей, ников, столов, ходов, результатов, рейтинга, лиг, кресел, турниров, чатов и опубликованного клубного контента.
2. Браузер отвечает за интерфейс, локальные настройки и временный UI-кэш. Клиентские поля `isAdmin`, `rating`, `winner`, `seatOwner`, `challengeStatus` сами по себе никогда не являются доказательством права или результата.
3. У каждой сущности есть неизменяемый серверный ID. Ник — изменяемое уникальное имя, а не идентификатор аккаунта.
4. Все критичные операции идемпотентны: повтор одного запроса/события не должен повторно начислять рейтинг, награду или менять владельца кресла.
5. Время дедлайнов, начало партии, тайм-ауты и расписание опираются на серверное UTC-время.
6. Миграция выполняется постепенно через адаптеры. До подтверждённого импорта старые ключи браузера не удаляются и не перезаписываются.
7. Сохраняем продуктовые сроки, уже заданные клубом: личные сообщения — 30 дней; общий архив обычных партий — 7 дней; личные записи — максимум 50 в интерфейсе; турнирные и значимые клубные итоги — долговременная история.

## 2. Логические домены

| Домен | Основные сущности | Источник истины |
|---|---|---|
| Identity | User, Credential, Session, NickReservation, Role, Presence | Auth + database |
| Profile | PlayerProfile, AvatarSelection, Contact, Preferences | Profile service |
| Game | Table, Seat, Spectator, Game, Move, GameEvent, GameResult | Game service |
| Rating | RatingAccount, RatingLedgerEntry, LeagueProgress, Award | Rating service / DB transaction |
| Legion | Throne, Qualification, Challenge, DefenceMatch, Penalty, Decision | Legion service |
| Tournaments | Event, Registration, Bracket, Pairing, Round, Standing, Prize | Tournament service |
| Messaging | Conversation, Message, DeliveryReceipt, Reaction, Pin | Messaging service |
| Club content | GazetteIssue, MediaAsset, CalendarEvent, Gift, Legend, ClubRecord | Club service |
| Lab | LabExperiment, LabParticipant, LabReplay | Game service with access rules |
| Audit | AdminAction, DomainEvent, MigrationBatch, ImportConflict | Audit/migration subsystem |

## 3. Схема сущностей

Ниже логическая схема. Типы намеренно нейтральны к конкретной СУБД; окончательные типы, индексы и миграции определяются после выбора платформы.

### 3.1 Аккаунт и профиль

- **users**: `id`, `status` (active/locked/closed), `created_at`, `updated_at`, `last_seen_at`, `version`.
- **credentials**: `user_id`, `password_hash`, `password_changed_at`, `must_reset_password`. Хэш создаётся сервером (Argon2id либо другой одобренный password-hashing алгоритм). Пароль и его повторно используемый эквивалент никогда не возвращаются клиенту.
- **sessions**: `id`, `user_id`, `created_at`, `expires_at`, `revoked_at`, `device_label`, `last_activity_at`. Секрет сессии хранится безопасно; предпочтительна защищённая cookie-сессия.
- **nicknames**: `id`, `user_id`, `normalized_nick`, `display_nick`, `created_at`, `released_at`. Уникальный индекс на активный `normalized_nick`; смена ника — атомарная операция с политикой резервирования старого имени.
- **player_profiles**: `user_id`, `avatar_id`, `board_id`, `bio`, `public_settings`, `updated_at`.
- **contacts**: `owner_user_id`, `contact_user_id`, `created_at`; уникальность пары и запрет самодобавления.
- **user_preferences**: только неавторитетные настройки интерфейса: звук, положение конверта, подсказки, визуальные предпочтения.

Старый локальный объект `me` нельзя переносить как одну серверную запись: профиль, контакты, личные сообщения, рейтинг и награды должны быть разделены по доменам. `me.nick` не доказывает владение аккаунтом.

### 3.2 Присутствие

- **presence_sessions**: `user_id`, `session_id`, `state` (online/away/in_game), `table_id`, `last_heartbeat_at`, `expires_at`.
- Онлайн-статус вычисляется по действующим сессиям и короткому TTL; закрытие вкладки не является единственным способом очистки.
- Heartbeat обновляет только присутствие. Он не меняет профиль, рейтинг или игровое состояние.
- Наличие игрока за столом подтверждается отдельной записью Seat, а не только presence.

### 3.3 Столы и партии

- **tables**: `id`, `kind` (regular/lab/defence/tournament/demo), `mode` (3x3/3x4/triangle), `visibility`, `join_policy`, `status`, `owner_user_id`, `created_at`, `updated_at`, `version`.
- **table_seats**: `table_id`, `seat` (0/1), `user_id`, `joined_at`, `left_at`. На один активный seat допускается только один пользователь.
- **table_spectators**: `table_id`, `user_id`, `joined_at`; уникальная активная пара table/user.
- **games**: `id`, `table_id`, `mode`, `status`, `started_at`, `finished_at`, `player0_id`, `player1_id`, `initial_state`, `final_state`, `result`, `finish_reason`, `rated`, `event_context`, `sequence`.
- **game_moves**: `game_id`, `sequence_no`, `player_id`, `from_cell`, `to_cell`, `created_at_server`, `client_event_id`. Уникальность `(game_id, sequence_no)` и `(game_id, client_event_id)`.
- **game_events**: append-only журнал начала, паузы, предложения ничьей, принятия реванша, отключения, тайм-аута и завершения.
- **game_results**: одна итоговая запись на `game_id`; содержит подтверждённый исход, причину, длительность и версию правил.
- **table_chat_messages**: отдельный поток чата стола с политикой доступа и срока хранения.

Сервер проверяет допустимость хода, текущую очередь, координаты, состояние доски и sequence. Клиент присылает намерение сделать ход, а не готовую новую доску. Конкурирующие ходы разрешаются атомарно: только один запрос может зафиксировать ожидаемый следующий sequence.

### 3.4 Рейтинг, лиги и достижения

- **rating_accounts**: `user_id`, `mode`, `rating`, `peak_rating`, `wins`, `losses`, `draws`, `updated_at`.
- **rating_ledger**: append-only: `id`, `game_id`, `user_id`, `mode`, `old_rating`, `delta`, `new_rating`, `k_factor`, `reason`, `created_at`. Уникальность результата на пользователя/партию.
- **league_progress**: `user_id`, `mode`, `league_code`, `achieved_at`, `source_game_id`.
- **awards**: `id`, `user_id`, `award_type`, `source_event_id`, `status`, `granted_at`, `claimed_at`. Уникальный ключ на тип награды и исходное событие.
- **personal_records** и **club_records**: значение, тип, режим, игрок, источник-партия/событие, время подтверждения.

Elo рассчитывает сервер из подтверждённого журнала ходов и условий зачёта. K=40 для защитного матча — правило сервера, а не число, принимаемое от клиента. Клубный раут исключается из обычного Elo по серверному контексту события. Дневные лимиты пары, минимальная длительность и минимальное число ходов проверяются по серверным данным.

### 3.5 Легионы и защита кресла

- **legion_thrones**: `id`, `mode`, `league_code`, `holder_user_id`, `shield_state`, `version`, `updated_at`.
- **legion_qualifications**: `user_id`, `mode`, `league_code`, `qualifying_count`, `window_started_at`, `status`.
- **legion_challenges**: `id`, `throne_id`, `challenger_user_id`, `holder_user_id`, `status`, `scheduled_at`, `created_at`, `resolved_at`, `version`.
- **legion_match_attendance**: `challenge_id`, `user_id`, `confirmed_at`, `checked_in_at`.
- **legion_decisions**: `challenge_id`, `decision_type`, `reason`, `actor_user_id`, `created_at`.
- **legion_penalties**: `id`, `user_id`, `challenge_id`, `penalty_type`, `starts_at`, `ends_at`, `status`.

Допустимые переходы статусов задаются серверной state machine. `resolved` — сохранённая история, а не активный вызов. Смена владельца кресла, щита, санкции и история решения фиксируются в одной транзакции с результатом защитной партии или технического решения.

### 3.6 Турниры и клубные рауты

- **events**: `id`, `event_type`, `title`, `starts_at`, `status`, `rules_version`, `created_by`.
- **event_registrations**: `event_id`, `user_id`, `registered_at`, `status`.
- **brackets** / **pairings** / **rounds**: сетка, номер раунда, участники, статус, следующий слот, исход.
- **event_results** / **event_prizes**: итог и награда с ссылкой на источник.
- Автоматическое создание субботнего раута должно иметь уникальный ключ события по клубному календарю, чтобы повторный scheduler не создавал дубль.
- Правила неявки, передачи прохода и Армагеддона версионируются и исполняются сервером; клиент только отображает решение.

### 3.7 Чаты и личные сообщения

- **conversations**: `id`, `kind` (direct/group/table), `created_at`.
- **conversation_members**: `conversation_id`, `user_id`, `joined_at`, `last_read_at`, `muted_until`.
- **messages**: `id`, `conversation_id`, `sender_user_id`, `body`, `created_at`, `edited_at`, `deleted_at`, `expires_at`, `client_message_id`.
- **message_receipts**: `message_id`, `user_id`, `delivered_at`, `read_at`.
- **message_reactions** / **message_pins**: отдельные связанные записи с проверкой прав.

Личные сообщения хранятся 30 дней, включая входящие и исходящие сообщения диалога. Срок задаётся серверным `expires_at`; очистка выполняется фоновой задачей, но API также не возвращает просроченные сообщения. Общий чат/групповой чат — отдельная политика хранения, которую надо утвердить отдельно, не выводить её автоматически из срока личных сообщений.

### 3.8 Газета, расписание, подарки, легенды и архив

- **gazette_issues**: `id`, `title`, `body_json`, `status` (draft/published/archived), `author_user_id`, `published_at`, `revision`.
- **media_assets**: `id`, `storage_key`, `mime_type`, `size_bytes`, `checksum`, `uploaded_by`, `created_at`. Файлы — объектное хранилище, не большие data URL в профиле.
- **calendar_events**: `id`, `title`, `starts_at`, `ends_at`, `visibility`, `status`, `created_by`.
- **club_gifts**: каталог подарков; **gift_awards** — кому, кем, когда и за что выдан подарок; отзыв — отдельное аудируемое событие.
- **club_legends**: проверенные клубные истории/достижения с источником.
- **game_archive_entries**: ссылка на партию и срок доступности. Общий архив обычных партий — 7 дней; турнирные/защитные/значимые результаты и личные записи хранятся по отдельной политике.

### 3.9 Лаборатория / Обсерватория

- **lab_experiments**: `id`, `owner_user_id`, `mode`, `visibility`, `locked`, `status`, `last_activity_at`.
- **lab_participants** и **lab_spectators**: членство с временными отметками и ролями.
- **lab_replays**: ссылка на сохранённую партию/последовательность ходов и владелец.
- Проверка доступа выполняется сервером при каждом join/read/action. Скрытый эксперимент не должен раскрываться через list/search/API; блокировка запрещает новых участников, но поведение уже подключённых зрителей задаётся текущими клубными правилами.

## 4. Транзакции, которые нельзя дробить

1. **Завершение зачётной партии:** закрыть игру один раз → проверить правила/античит → записать результат → изменить два rating account → добавить две ledger entries → обновить лиги/награды/рекорды → обновить Legion/турнирный контекст, если применимо → создать событие для клиентов. Всё в одной транзакции либо через надёжный transactional outbox с идемпотентной обработкой.
2. **Защитный матч:** проверить активный challenge и состав пары → принять результат → сменить/сохранить кресло и щит → записать решение/санкции/квалификацию → закрыть challenge как resolved. Один исходный event ID.
3. **Посадка за стол:** атомарно проверить свободное место, доступ и запрет параллельной посадки; создать Seat только один раз.
4. **Ход:** проверить expected sequence и право игрока → записать ход и новое состояние → обновить серверные часы → разослать событие.
5. **Выдача награды/подарка:** проверить право издателя и уникальность источника → записать выдачу и аудит в одной транзакции.
6. **Публикация Газеты/расписания:** проверить редакторскую роль → сохранить revision → опубликовать указатель на версию; черновик не становится публичным автоматически.

## 5. API-контракт первого приближения

Префикс `/api/v1`; точные URL и формат ошибок уточняются после выбора backend. Все изменяющие запросы требуют авторизованной сессии, проверки прав и idempotency key там, где повтор опасен.

| Группа | Операции |
|---|---|
| Auth | `POST /auth/register`, `/auth/login`, `/auth/logout`, `/auth/password/reset-request`, `/auth/password/reset`, `GET /auth/session` |
| Profile | `GET/PATCH /me`, `GET /players/{id}`, `PUT/DELETE /me/contacts/{playerId}` |
| Presence | realtime heartbeat/leave; `GET /presence?ids=...` |
| Hall/tables | `GET /tables`, `POST /tables`, `POST /tables/{id}/join`, `POST /tables/{id}/leave`, `POST /tables/{id}/spectate` |
| Games | `POST /tables/{id}/games`, `POST /games/{id}/moves`, `POST /games/{id}/draw-offers`, `POST /games/{id}/finish`, `GET /games/{id}` |
| Rating | `GET /players/{id}/ratings`, `GET /players/{id}/rating-history`, `GET /players/{id}/leagues`, `GET /records` |
| Legion | `GET /thrones`, `POST /thrones/{id}/challenges`, challenge accept/decline/check-in/resolve operations |
| Events | `GET /events`, `POST /events/{id}/register`, tournament pairing/result operations (admin/system only) |
| Messaging | `GET /conversations`, `POST /conversations/direct`, `GET /conversations/{id}/messages`, `POST /conversations/{id}/messages`, read/reaction/pin operations |
| Gazette/club | read published issues/events/gifts; admin-only draft, publish, revision, gift award and revocation operations |
| Lab | create/join/leave/lock/hide/replay operations with owner/participant policy |

Серверные ответы возвращают нормализованные DTO и `version`/sequence. Не возвращать хэши паролей, session secrets, скрытые данные приватных диалогов, административные внутренние поля или персональные данные, не нужные текущему экрану.

## 6. Realtime-события

Минимальный общий конверт события:

```json
{
  "eventId": "server-generated-id",
  "type": "game.move.committed",
  "aggregateId": "game-id",
  "sequence": 12,
  "occurredAt": "UTC timestamp",
  "payload": {}
}
```

События первой очереди: `presence.changed`, `table.created`, `table.updated`, `seat.changed`, `spectator.changed`, `game.started`, `game.move.committed`, `game.finished`, `chat.message.created`, `message.read`, `legion.challenge.updated`, `event.updated`, `gazette.issue.published`.

Клиент должен уметь переподключиться, запросить snapshot после последнего sequence и безопасно обработать повтор события. События не заменяют API-проверку прав.

## 7. Безопасность и роли

- Роли: `member`, `moderator`, `editor`, `admin`, `system` (точные полномочия утвердить отдельно). Роль хранится и проверяется сервером.
- Каждая админская операция проверяет permission на сервере и создаёт `admin_actions` с актором, целью, причиной, временем и результатом.
- Ограничение частоты входа, регистрации, отправки сообщений, ходов и административных действий.
- Защита от CSRF при cookie-сессии, XSS при выводе пользовательского текста, повторной отправки, enumeration аккаунтов и IDOR по чужим профилям/сообщениям/экспериментам.
- Секреты только в серверном secret manager / переменных окружения хостинга. Ни в HTML, JSON для клиента, GitHub Pages bundle или публичном репозитории.
- Резервные копии БД и медиа, журнал аудита, проверка восстановления из backup до запуска клуба.
- Старые встроенные клиентские пароли считать скомпрометированными; до запуска публичной серверной авторизации их нужно ротировать. Не копировать старые пароли в новую систему.

## 8. Миграция существующих локальных профилей

1. Добавить в прототип явный экспортный формат без паролей, административных флагов и недоверенных полей рейтинга/кресел.
2. Экспортировать локальные данные только по явному действию владельца профиля; показать перечень включаемых данных и дату снимка.
3. Пользователь создаёт/подтверждает серверный аккаунт. Один ник не считается подтверждением владения; предусмотреть безопасную процедуру claim/verification.
4. Импортировать профиль, контакты, личные записи и доступную историю с привязкой к новому `userId`; спорные/конфликтные поля поместить в отчёт, а не выбирать молча.
5. Рейтинги, достижения, кресла и турнирные результаты из localStorage импортировать как **неподтверждённые исторические данные** либо переносить только после отдельной проверки. Не превращать клиентский рейтинг в официальный Elo.
6. Личные сообщения: отдельно согласовать экспорт/перенос с учётом приватности обеих сторон и срока 30 дней; не импортировать переписку одного участника в чужой аккаунт без законного основания.
7. Выполнить dry-run, показать отчёт и количество записей; после успешной проверки подтвердить импорт. Оригинальные ключи браузера не удалять автоматически.
8. После периода параллельной проверки переключить чтение/запись по одному домену; только затем отключать локальный источник истины для этого домена.

## 9. План реализации по этапам

- **S0 — решение по платформе:** выбрать hosting/backend, базу, realtime, объектное хранилище, авторизацию, резервное копирование и бюджет/лимиты.
- **S1 — фундамент:** проект, окружения dev/staging/prod, миграции БД, секреты, логирование, мониторинг, backup/restore.
- **S2 — auth/profile:** регистрация, вход, сессии, уникальные ники, claim существующих профилей, роли.
- **S3 — realtime foundation:** presence, общий чат и личные сообщения с 30-дневной политикой.
- **S4 — game core:** столы, места, зрители, серверная валидация ходов, таймеры, завершение партии.
- **S5 — competitive core:** Elo ledger, лиги, рекорды, Легионы, защитные матчи, античит.
- **S6 — club operations:** рауты/турниры, Газета, расписание, подарки, легенды, медиа.
- **S7 — cutover:** параллельная проверка, миграция, откатный план, выключение локальных источников истины по доменам.

## 10. Решения, которые пока намеренно НЕ приняты

Не выбираем backend-провайдера, СУБД, хостинг, библиотеку realtime, платный тариф, схему входа через внешние соцсети или обязательную регистрацию по телефону/email. Эти решения зависят от бюджета, простоты администрирования, географии/доступности, лимитов бесплатного тарифа, резервного копирования и требований приватности. До сравнения вариантов не добавлять SDK или секреты в `index.html`.

Также отдельно нужно утвердить: срок хранения общего чата и чата стола; кто может редактировать/удалять сообщения; точную матрицу ролей; способ подтверждения старых ников; политику восстановления доступа; публичность личных рекордов; архивирование турнирных replay.

## 11. Критерии готовности первого серверного прототипа

- Два независимых устройства видят одинаковый зал, места, ходы и результаты.
- Одновременная посадка/ход не создают двойное состояние.
- Переподключение восстанавливает серверный snapshot и пропущенные события.
- Повторная отправка результата не дублирует Elo, award, record или prize.
- Подделка клиентом рейтинга, роли, владельца кресла или результата отклоняется сервером.
- Личные сообщения доступны только участникам диалога и автоматически истекают через 30 дней.
- Админские действия проверяются сервером и попадают в аудит.
- Выполнены backup/restore, тест миграции и откат.
- Существующий HTML остаётся доступен в прототипном режиме до успешного cutover.

## 12. Границы документа

Это архитектурная спецификация, составленная по статическим аудитам `GALMA_AUTH_AUDIT.md`, `GALMA_SYSTEMS_STORAGE_MAP.md` и `GALMA_DATA_FLOWS.md`, а также по зафиксированным правилам клуба. Это не готовая реализация, не схема применённой базы данных и не подтверждение работы API. Никакие изменения в `index.html`, аккаунтах или пользовательских данных этим документом не вносятся.
