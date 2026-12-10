---
name: blender-models
description: "Use whenever you make or change a 3D model for the Roblox game in Blender: map props, furniture, lamps, items, any new object or a redo of an old one. Covers the fixed art style (chunky low-poly PS1, fixed palette, dark outline, no white), the build script, export, upload to Roblox and putting the model on the map in Studio."
---

# Blender-модели в фирменном стиле

Все модели игры делаются **скриптом** в Blender, а не руками. Так стиль остаётся одинаковым,
а любую модель можно пересобрать. Основной скрипт: `art/station-props/station_props.py`
(Blender 5.2: `"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" --background --python <script> -- <flags>`;
после обновления Blender номер версии в пути меняется).
Предметы, которые носят в руках, лежат в `art/small-items`, `art/containers`, `art/fuel-capsule`,
`art/hazmat-suit`. Новые предметы карты добавляй в `station_props.py`.

## Стиль (обязательно)

- **Чанки-лоуполи, PS1**: плоское затенение, без фасок, цилиндры 6–8 граней, 200–1500 треугольников
  на предмет (большие машины до ~2000). Пропорции чуть приземистее реальных.
- **Пиксельная текстура**: один атлас 128 px (ячейки 8 px, увеличен x4 без сглаживания), у каждого
  цвета 3 оттенка (свет/середина/тень) с лёгкой грязью. Детали (решётки, кнопки, знаки, надписи)
  рисуются как **декали** в атласе (`DECALS`, `build_texture`), а не геометрией.
- **Палитра** (только эти цвета, ключи `COLORS`): Reactor Blue #2F8CFF, Core Glow #6FE6FF, Hazard
  Yellow #FFC531, Status Green #7EE04B, Alarm Red #E8413C, Rust #D2732B, Wood #B7792F, Steel #8A94A3,
  Graphite #4A515C, Dark #3A414C, Concrete #C8C2B4, Cream #F2E9D0 и остальные из `COLORS`.
  Новый цвет добавляй только если правда нужен: атлас вмещает 21 цвет x 3 оттенка.
- **Правило цвета**: синий = энергия/вода, жёлтый = осторожно/можно нажать, лайм = токсично,
  красный = авария, зелёный = токсично или «OK». Один акцентный цвет на предмет.
- **Никаких белых предметов**: корпуса серые или тёмные. Светлые акценты (кремовый, светло-серый) можно.
- **Не страшно**: весело и чисто. Ни крови, ни «глаз» из трещин.
- **Читается за 1 секунду**: сильный силуэт, толстый тёмный контур #1B1F27 (отдельный меш
  «вывернутая оболочка», CastShadow выключен) и, если есть, светящаяся часть.
- **Свечение**: отдельный меш `Glow<Colour>` (Cyan/Green/Yellow/Red/Blue), в Studio становится Neon.
  Стекло: меш `Glass`. Деталь, которую игра перекрашивает: свой меш (как `Cloth` у швабры).

## Оси и размеры

- Blender X = поперёк фасада, Z = вверх, **-Y = перёд**. В Roblox перёд модели = -Z; Blender +X
  становится -X модели (это поворот, не зеркало).
- Предмет карты строится **точно по размеру деталей**, которые он одевает (`measure` ниже),
  с центром в начале координат, на 0.05 меньше с каждой стороны (`INSET`), чтобы SurfaceGui
  старых деталей оставались видны.
- Хелперы: `bx` / `box` (коробки), `zcyl` / `cyl` (призмы по оси), `plate` (декаль на грани),
  `tag(faces, key)` (цвет, декаль, `Glow*`, `Glass`, `Cloth`). Повороты применяй к **набору
  уникальных вершин** (`{v for f in faces for v in f.verts}`), иначе вершина повернётся несколько раз.

## Порядок работы

1. **Спроси** (скилл ask-first), если не ясно, что за предмет, где стоит и как с ним играют.
2. **Замерь место** в Studio: добавь запись в `art/station-props/dress_spec.luau` и запусти
   `require(game.ServerStorage.PropDress:Clone())("measure")` через `execute_luau`.
   Для нового предмета без детали на карте используй `at = CFrame` (или создай деталь карты,
   если с ней будет играть код).
3. **Напиши конструктор** `def name(bm, tag, W, H, D)` и строку в `PROPS`
   (имя, конструктор, (W, H, D), толщина контура 0.02–0.06). Новый предмет допиши и в `BATCH2`.
4. **Собери**: `-- --batch2` (только новые предметы + куб-маркер) или без флага (всё).
   Посмотри рендеры `preview_*.png` (группы в `groups`) и исправь, что видно.
5. **Загрузи** FBX: первый раз `POST /assets/v1/assets` (open_cloud_invoke, assetType Model),
   потом новые ревизии `PATCH /assets/v1/assets/<id>`; жди операцию `done`.
   Ассет второй партии: 118150167970869 (первая: 85494034358943).
   Ревизию может загрузить только владелец ассета. Если PATCH отвечает «Creator is unauthorized
   to update the Asset», собери только новые предметы флагом `-- --only Name1,Name2`
   (файл `station_props_<name>.fbx` с кубом-маркером) и загрузи их отдельным ассетом через POST.
   Библиотека заменяет только модели с теми же именами, остальные остаются.
   Отдельные ассеты: Corkboard 95568108058629 (аккаунт Ivan), StationComputer + StationComputerWall
   121032824806739 (аккаунт Mikhail), StatusBoard + StatusBoardHanging + ReactorPanel 140246672435145
   (аккаунт Mikhail), ShowerGuideSign 117019527999028 (аккаунт Ivan).
   KP2 + CoolantPump + двери (флаг `-- --set b8`) 115670323837989 (аккаунт Mikhail). Двери ставит
   `art/station-props/place_doors.luau` (не dress): папка NuclearBase.Doors, их двигает DoorServer.
   Интерьер комнаты с мусором (`-- --set b9`) 137651585258308 + BinRow/Baler 84043376783855, двери без рамок
   138554006716109 (всё аккаунт Mikhail). BunkBed v2 (лестница до пола, `-- --only BunkBed`) 138302112750645
   (аккаунт Mikhail): в Studio заменён на месте (те же pivot и масштаб), не через dress; невидимые лестницу
   и сиденья ставит BunkServer. Если загрузка кончилась «Unknown Error», меши могут быть битыми, а
   повторная загрузка той же геометрии берёт те же битые меши: чуть измени геометрию и проверь
   `AssetService:CreateMeshPartAsync`.
   Toilet v2 (`-- --only Toilet`, открытая крышка, вода — меш `Water`, в Studio полупрозрачный синий)
   111234467551230 (владелец игры, user 4433150586): в Studio заменён на месте (те же pivot), не через
   полный dress, чтобы не сбросить растянутую вручную рамку зеркала. Уровень воды = Config.Toilet.Bowl.
   PunchingBag (`-- --only PunchingBag`) 105837287200182 (аккаунт Mikhail): стоит не через dress, а Model
   `Rooms.LivingQuarters.Props.PunchingBag` с невидимой деталью Hitbox и атрибутом HangPoint (её качает
   FitnessController).
   FuelRodPanel v2 (`-- --only FuelRodPanel`, по пояс, овальный верх, три гнезда, стержни стоят вертикально)
   105154433782197 (владелец игры, user 4433150586): в Studio заменён на месте. Деталь `ReactorCore.FuelRodPanel`
   12 x 3.5 x 3.6 стоит на полу; невидимые `FuelSlot1..3` смотрят Front вниз, Up к игрокам, их грань = верх
   внутренней панели модели (zp). Табличку FUEL ROD SLOTS убрали.
   Табличку с картинкой рисуй пикселями в свободной области атласа (своя декаль, как `showerguide`).
6. **Вставь** в Studio (`insert_asset`, родитель `game.ServerStorage`, имя `StationPropsImport`)
   и собери библиотеку: `require(game.ServerStorage.PropLibrary:Clone())()`. Предметы для рук
   (`ITEMS` в build_library.luau) уходят в `ServerStorage.ItemModels`, остальное в `PropModels`.
7. **Расставь**: `require(game.ServerStorage.PropDress:Clone())("dress")`. Старые детали становятся
   невидимыми, но сохраняют логику, подсказки и коллизии. Откат: `"undress"`.
   Поля spec: `each`, `where`, `attach` ("cframe"/"yaw"), `keep` (деталь остаётся видимой:
   экраны, лампы, зеркало), `reshape` {Size, Offset, Shape, Turn}, `add` (новая деталь), `at`.
   Деталь, которую код перекрашивает (лампа, микрофон), не прячь: сделай её частью модели
   через `keep` + `reshape`.
8. **Проверь**: скриншоты в Studio (`screen_capture` с камерой) и скилл zfight-check для
   деталей, которые ты двигал или создал (MeshPart он не проверяет, их смотри глазами).
9. **Обнови файлы в Studio**: если менял `dress_props.luau` / `dress_spec.luau` /
   `build_library.luau`, перенеси их Source в `ServerStorage.PropDress` / `.Spec` / `PropLibrary`.
10. **Мебель для сидения** (стулья, диваны, мешки): деталь получает атрибуты Sittable / SitFacing /
    SitHeight / SitName из `art/station-props/sit_spots.luau`, а SeatServer ставит туда невидимые Seat
    с подсказкой «Sit». Новый стул — строка в SPOTS. После `furnish_rooms.luau` запускай
    `sit_spots.luau` заново. Перед длинной стороной кровати ничего не ставь: там встаёт проснувшийся.

## Отчёт пользователю

Коротко: какие модели, где стоят, сколько треугольников, номер ассета и ревизии, что проверено
скриншотами, что не удалось проверить. Коммит только с разрешения.
