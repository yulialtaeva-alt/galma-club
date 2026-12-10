# Galma Club — сравнение backend-платформ

Дата проверки: 2026-12-10  
Статус: предварительное сравнение; платформа ещё не выбрана.  
Контекст: клубный веб-клиент, пошаговые онлайн-партии, realtime-чат/presence, профили, транзакционные Elo/лиги/кресла/турниры, фото и редакторский контент. Приоритеты — небольшой бюджет, безопасная настройка, минимальная административная нагрузка, возможность начать на бесплатном уровне.

## Короткий вывод

**Наиболее естественный технический кандидат для Galma сейчас — Supabase.** Его PostgreSQL хорошо соответствует связанным сущностям и атомарным операциям клуба; Auth, Storage, Edge Functions и Realtime собраны в одной платформе, а регион London доступен. Но бесплатный Supabase приостанавливает неактивные проекты после недели и не включает автоматические резервные копии. Поэтому его можно использовать для прототипа/разработки, но нельзя обещать постоянную работу клуба на $0.

**Firebase** — сильный вариант для realtime и быстрого старта, но основная Firestore-модель документная. Для Galma с транзакциями «партия + два рейтинга + награды + кресло + история» придётся аккуратно проектировать документные транзакции/серверные функции или отдельно добавлять SQL Connect/Cloud SQL. Это больше архитектурных развилок.

**Appwrite** — интересная альтернатива с Auth, Storage, Realtime и TablesDB (реляционные таблицы и транзакции). Однако Appwrite Cloud пока не имеет доступного региона London; ближайший из перечисленных — Frankfurt. Нативный managed PostgreSQL — отдельная платная опция/выделенный ресурс, а не то же самое, что бесплатный shared TablesDB.

## Сравнение

| Критерий | Supabase | Firebase | Appwrite Cloud |
|---|---|---|---|
| База | PostgreSQL, SQL и ограничения БД | Firestore — NoSQL документы; также Realtime Database; SQL Connect — отдельный SQL путь | TablesDB — реляционные таблицы; DocumentsDB; отдельный managed PostgreSQL/MySQL |
| Транзакции для Elo/кресел | Естественная модель SQL-транзакций | Firestore transactions/batched writes, но связи и агрегаты проектируются под документы | TablesDB поддерживает транзакции; native PostgreSQL — полный SQL на платном выделенном ресурсе |
| Realtime | Broadcast, Presence, Postgres Changes по WebSocket | Firestore listeners и Realtime Database; Cloud Functions для серверной логики | Realtime по подпискам на ресурсы и их разрешениям |
| Auth | Встроенный Supabase Auth | Firebase Authentication | Appwrite Auth |
| Медиа | Storage buckets | Cloud Storage for Firebase | Appwrite Storage |
| Бесплатный старт | Free: 500 MB DB, 1 GB Storage, 5 GB egress, 50K MAU; до 2 активных проектов | Spark: бесплатные квоты, без обязательной оплаты; Firestore 1 GiB, до 20K writes/day и 50K reads/day; RTDB 1 GB и 10 GB downloads/month, лимит 100 одновременных подключений на Spark | Free: 5 GB bandwidth, 2 GB storage, 75K MAU, 750K executions; 2 проекта |
| Ограничение бесплатного уровня | Проект может быть paused после 1 недели бездействия; автоматических backups нет | Превышение квот требует перехода на Blaze для ряда сервисов; расходы зависят от операций/трафика | Free-проекты приостанавливаются после недели бездействия; shared resource quotas |
| География для клуба | Есть точный регион London `eu-west-2` | Firestore London `europe-west2`; Functions London доступен, но 2nd gen — по Tier 2 pricing | London указан как coming soon; Frankfurt доступен |
| Операционная сложность для Galma | Средняя/низкая: одна SQL-модель для большинства данных | Средняя/высокая: документная модель + правила/функции и отдельный SQL вариант | Средняя: TablesDB проще, но выбор между TablesDB и native SQL влияет на модель/стоимость |

## Детали по каждому кандидату

### 1. Supabase — предпочтительный кандидат для тестового backend

Плюсы:
- PostgreSQL подходит для таблиц users, games, moves, rating_ledger, thrones, challenges, tournaments, messages и связей между ними.
- Уникальные индексы, внешние ключи, блокировки и транзакции помогают защищать одновременную посадку, ход и итог партии.
- Есть Auth, Storage, Edge Functions, Realtime Broadcast и Presence.
- Для региона можно выбрать London `eu-west-2`; выбор региона фиксируется при создании проекта и не меняется простой настройкой.
- Публичный клиентский ключ допустим только при включённом RLS и безопасных политиках. Секретные/service-role ключи остаются на сервере.

Минусы/риски:
- Free — не production SLA: проект приостанавливается после 7 дней бездействия; автоматических backup нет.
- Бесплатная БД ограничена 500 MB, Storage 1 GB, egress 5 GB; realtime quota и количество одновременных соединений тоже ограничены.
- Для серьёзной эксплуатации понадобится платный план, резервное копирование и мониторинг. Текущая опубликованная цена Pro начинается от $25/месяц; compute/дополнительные ресурсы и сверхлимиты нужно оценивать отдельно.
- Postgres Changes проще для первых тестов, но документация рекомендует Broadcast для более масштабируемых сценариев; приватные каналы требуют корректной Realtime Authorization.

Вывод: лучший баланс соответствия модели Galma и простоты, если принять, что бесплатный тариф — только этап разработки и испытаний.

### 2. Firebase — хороший realtime, но менее прямой путь к модели Galma

Плюсы:
- Spark даёт бесплатный старт без платёжного метода; Firebase Auth, Firestore listeners и Realtime Database удобны для клиентского realtime.
- Firestore имеет регион London `europe-west2`; Cloud Functions также доступны в London (для 2nd gen — тарифный Tier 2).
- Подходит для presence/chat и быстро обновляемых интерфейсов.

Минусы/риски:
- Firestore — документная NoSQL база. Связанные сущности и запросы Galma потребуют денормализации, дублирования агрегатов и строгого серверного кода.
- Транзакции Firestore полезны, но сложную цепочку результата партии, Elo, наград и смены кресла нужно строить как серверную команду с идемпотентностью; не полагаться на клиентские записи.
- SQL Connect/Cloud SQL может приблизить модель к PostgreSQL, но добавляет ещё один сервис и отдельные затраты/настройки. Это уже не «самый простой бесплатный Firebase».
- В Realtime Database на Spark лимит 100 одновременных подключений; Blaze расширяет лимит, но оплачивается трафик/хранение сверх бесплатных квот.

Вывод: возможен, если realtime/экосистема Google важнее SQL-естественности. Для текущей архитектуры Galma это не самый прямой путь.

### 3. Appwrite — сильный self-hosted/managed кандидат

Плюсы:
- Auth, Storage, Functions и Realtime в одной платформе.
- TablesDB — структурированные реляционные таблицы с отношениями, индексами и транзакциями.
- Можно self-host Appwrite, сохраняя контроль над инфраструктурой; либо использовать Appwrite Cloud.
- Free plan включает 2 проекта, 5 GB bandwidth, 2 GB storage и 75K MAU (проверять актуальные квоты перед запуском).

Минусы/риски:
- В текущем списке Appwrite Cloud доступны Frankfurt, New York, Sydney, San Francisco, Singapore и Toronto; London пока обозначен как coming soon.
- TablesDB — абстрагированный API, не прямой SQL. Native managed PostgreSQL доступен как отдельный ресурс на платном выделенном compute; опубликованные стартовые цены — от $10/месяц за compute, плюс условия платформы.
- Self-hosting снимает привязку к облачному региону, но переносит на владельца клуба обновления, безопасность, резервные копии, мониторинг и восстановление. Это противоречит желанию минимальной админ-нагрузки, если нет человека, который постоянно обслуживает сервер.

Вывод: интересен, если понадобится self-hosting или TablesDB окажется достаточно. Для минимальной админ-нагрузки и размещения в Лондоне пока уступает Supabase.

## Рекомендация для Galma

1. **Не подключать Firebase и Appwrite параллельно и не добавлять их SDK в текущий `index.html`.**
2. Рассматривать Supabase как первый кандидат для отдельного тестового проекта в регионе London, не как окончательно выбранный production backend.
3. До регистрации проекта провести короткий технический spike на тестовых данных: создать схему пользователей/столов/ходов/рейтингов, транзакцию завершения партии, защищённый realtime-канал и тест двух независимых клиентов.
4. Отдельно проверить, как безопасно реализовать серверные команды: ход, завершение игры, Elo, защитный матч, раут. Критичные операции должны выполняться серверной функцией/транзакцией; клиент не должен иметь прямого права менять rating ledger, роли или владельца кресла.
5. Если spike подтверждает удобство и стоимость, создать dev и staging, настроить backup/restore и только затем подключать прототип небольшими адаптерами.

Это техническая рекомендация, не выбор тарифа и не регистрация аккаунта. Создание проекта, включение платного плана и ввод платёжных данных без отдельного подтверждения не выполнять.

## Официальные источники

- Supabase pricing: https://supabase.com/pricing
- Supabase billing / free project pause: https://supabase.com/docs/guides/platform/billing-on-supabase
- Supabase regions (включая London): https://supabase.com/docs/guides/platform/regions
- Supabase Realtime: https://supabase.com/docs/guides/realtime
- Supabase Realtime Broadcast / Postgres Changes: https://supabase.com/docs/guides/realtime/subscribing-to-database-changes
- Firebase pricing: https://firebase.google.com/pricing
- Firebase Firestore data model: https://firebase.google.com/docs/firestore/data-model
- Firebase Firestore locations: https://firebase.google.com/docs/firestore/locations
- Firebase Functions locations: https://firebase.google.com/docs/functions/locations
- Firebase Realtime Database billing: https://firebase.google.com/docs/database/usage/billing
- Appwrite pricing: https://appwrite.io/pricing
- Appwrite database model: https://appwrite.io/docs/products/databases
- Appwrite Realtime: https://appwrite.io/products/realtime
- Appwrite Cloud regions: https://appwrite.io/docs/products/network/regions

## Ограничения сравнения

Квоты и цены меняются. Значения выше — снимок официальных страниц на дату проверки, а не обещание будущей цены. Реальную стоимость нельзя точно вычислить без числа активных игроков, частоты realtime-событий, объёма медиа, хранения replay и трафика. Не выполнялась регистрация, не создавались облачные проекты и не вводились платёжные данные.
