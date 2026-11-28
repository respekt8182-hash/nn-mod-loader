local panel = {}
local references

local function color(r, g, b, a)
    local function linear(value)
        return value <= 10 and value / 3294.6 or ((value / 255 + 0.055) / 1.055) ^ 2.4
    end
    return { R = linear(r), G = linear(g), B = linear(b), A = a or 1 }
end

local ink = color(235, 242, 244)
local muted = color(160, 182, 189)
local accent = color(244, 186, 108)
local ice = color(147, 218, 227)
local green = color(156, 211, 169)
local red = color(255, 151, 134)
local edge = color(71, 105, 117)
local surface = color(13, 24, 31, 0.98)
local cardColor = color(25, 44, 53)
local controlColor = color(51, 75, 85)

local function margin(left, top, right, bottom)
    return { Left = left, Top = top, Right = right, Bottom = bottom }
end

local function create(className, outer)
    local class = StaticFindObject("/Script/UMG." .. className)
    assert(class:IsValid(), "Missing widget class " .. className)
    return StaticConstructObject(class, outer)
end

local function setColor(widget, value)
    widget:SetColorAndOpacity({ SpecifiedColor = value, ColorUseRule = 0 })
end

local function text(parent, value, size, shade, wrap)
    local widget = create("TextBlock", parent)
    local font = widget.Font
    font.Size = size
    widget:SetFont(font)
    setColor(widget, shade)
    if wrap then widget:SetAutoWrapText(true) end
    widget:SetText(FText(value))
    return widget
end

local function stack(column, widget, bottom)
    column:AddChildToVerticalBox(widget):SetPadding(margin(0, 0, 0, bottom or 0))
end

local function beside(row, widget, right, fill)
    local slot = row:AddChildToHorizontalBox(widget)
    slot:SetPadding(margin(0, 0, right or 0, 0))
    if fill then slot:SetSize({ Value = 1, SizeRule = 1 }) end
    return slot
end

local function border(parent, shade, padding)
    local widget = create("Border", parent)
    widget:SetBrushColor(shade)
    widget:SetPadding(padding)
    return widget
end

local function clip(value, size)
    if not value then return "" end
    local offset = utf8.offset(value, size + 1)
    return offset and value:sub(1, offset - 1) .. "…" or value
end

local function set(widget, value, shade)
    widget:SetText(FText(value))
    if shade then setColor(widget, shade) end
end

local function show(widget, visible)
    widget:SetVisibility(visible and 0 or 1)
end

local function control(parent, value, shade)
    local widget = create("Button", parent)
    widget:SetBackgroundColor(controlColor)
    local label = text(widget, value, 16, shade or ink)
    widget:SetContent(label)
    return { widget = widget, label = label }
end

local function loadTexture(world, path)
    local rendering = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local texture = rendering:ImportFileAsTexture2D(world, path)
    assert(texture and texture:IsValid(), "Cannot read texture " .. path)
    return texture
end

local function gear(parent, texture)
    local item = control(parent, "i", ice)
    if not texture then return item end
    local size = create("SizeBox", item.widget)
    size:SetWidthOverride(22)
    size:SetHeightOverride(22)
    local image = create("Image", size)
    image:SetBrushFromTexture(texture, false)
    size:SetContent(image)
    item.widget:SetContent(size)
    return item
end

local function hold(root)
    if not references or not references:IsValid() then
        local class = StaticFindObject("/Script/Engine.ObjectReferencer")
        local outer = StaticFindObject("/Engine/Transient")
        local flags = EObjectFlags.RF_Transient | EObjectFlags.RF_MarkAsRootSet
        references = StaticConstructObject(class, outer, FName("NNModLoaderPanelReferences"), flags)
    end
    references.ReferencedObjects = root and { root } or {}
end

local function makeCard(column, gearTexture)
    local card = border(column, cardColor, margin(9, 8, 9, 8))
    local row = create("HorizontalBox", card)
    card:SetContent(row)
    local cover = create("SizeBox", row)
    cover:SetWidthOverride(86)
    cover:SetHeightOverride(86)
    local coverFrame = border(cover, controlColor, margin(0, 0, 0, 0))
    cover:SetContent(coverFrame)
    local coverStack = create("Overlay", coverFrame)
    coverFrame:SetContent(coverStack)
    local image = create("Image", coverStack)
    local imageSlot = coverStack:AddChildToOverlay(image)
    imageSlot:SetHorizontalAlignment(0)
    imageSlot:SetVerticalAlignment(0)
    local monogram = text(coverStack, "", 32, ice)
    local letterSlot = coverStack:AddChildToOverlay(monogram)
    letterSlot:SetHorizontalAlignment(2)
    letterSlot:SetVerticalAlignment(2)
    beside(row, cover, 12):SetVerticalAlignment(2)

    local info = create("VerticalBox", row)
    beside(row, info, 0, true)
    local top = create("HorizontalBox", info)
    stack(info, top, 2)
    local name = text(top, "", 25, ink)
    beside(top, name, 6, true)
    local details = gear(top, gearTexture)
    beside(top, details.widget)
    local description = text(info, "", 16, muted, true)
    stack(info, description, 5)
    local bottom = create("HorizontalBox", info)
    stack(info, bottom)
    local scope = text(bottom, "", 15, muted)
    beside(bottom, scope, 5, true)
    local toggle = control(bottom, "")
    beside(bottom, toggle.widget)
    stack(column, card, 7)
    return { card = card, name = name, image = image, monogram = monogram, description = description,
        scope = scope, details = details, toggle = toggle }
end

function panel.open(world, gearPath)
    local viewport = FindFirstOf("GameViewportSubsystem")
    assert(viewport:IsValid(), "GameViewportSubsystem unavailable")
    local root = create("SizeBox", world)
    root:SetVisibility(4)
    root:SetWidthOverride(670)
    local frame = border(root, edge, margin(1, 2, 1, 1))
    root:SetContent(frame)
    local body = border(frame, surface, margin(19, 13, 19, 13))
    frame:SetContent(body)
    local column = create("VerticalBox", body)
    body:SetContent(column)

    local header = create("HorizontalBox", column)
    beside(header, text(header, "NN Mod Loader", 31, ink), 0, true)
    local version = text(header, "", 17, ice)
    beside(header, version, 9)
    local close = control(header, "×")
    beside(header, close.widget)
    stack(column, header, 7)

    local releaseRow = create("HorizontalBox", column)
    local releaseText = text(releaseRow, "", 16, muted)
    beside(releaseRow, releaseText, 8, true)
    local update = control(releaseRow, "Обновить", accent)
    beside(releaseRow, update.widget)
    stack(column, releaseRow, 10)

    local sessionBox = border(column, cardColor, margin(10, 6, 10, 6))
    local sessionLabel = text(sessionBox, "", 16, ice, true)
    sessionBox:SetContent(sessionLabel)
    stack(column, sessionBox, 12)

    local heading = text(column, "", 15, muted)
    stack(column, heading, 6)
    local rows = {}
    local loaded, gearTexture = pcall(loadTexture, world, gearPath)
    for index = 1, 3 do rows[index] = makeCard(column, loaded and gearTexture or nil) end
    local more = border(column, cardColor, margin(10, 8, 10, 9))
    local moreColumn = create("VerticalBox", more)
    more:SetContent(moreColumn)
    local detailTitle = text(moreColumn, "", 17, ice, true)
    stack(moreColumn, detailTitle, 4)
    local detailBody = text(moreColumn, "", 16, ink, true)
    stack(moreColumn, detailBody)
    stack(column, more, 8)

    local footer = create("HorizontalBox", column)
    local keys = text(footer, "", 15, muted, true)
    beside(footer, keys, 7, true)
    local previous = control(footer, "‹", ice)
    local nextPage = control(footer, "›", ice)
    beside(footer, previous.widget, 6)
    beside(footer, nextPage.widget)
    stack(column, footer)

    local slot = {
        Anchors = { Minimum = { X = 1, Y = 0 }, Maximum = { X = 1, Y = 0 } },
        Alignment = { X = 1, Y = 0 },
        Offsets = margin(-22, 22, 0, 0),
        ZOrder = 10020,
        bAutoRemoveOnWorldRemoved = true,
    }
    hold(root)
    if not viewport:AddWidget(root, slot) then
        hold(nil)
        error("Could not attach mod panel")
    end
    return { root = root, world = world, viewport = viewport, rows = rows, close = close, update = update,
        version = version, releaseText = releaseText, sessionLabel = sessionLabel, heading = heading,
        more = more, detailTitle = detailTitle, detailBody = detailBody, keys = keys,
        previous = previous, nextPage = nextPage }
end

function panel.visible(view)
    return view and view.root:IsValid() and view.viewport:IsValid() and view.viewport:IsWidgetAdded(view.root)
end

function panel.close(view)
    if panel.visible(view) then view.viewport:RemoveWidget(view.root) end
    hold(nil)
end

local scopes = {
    shared = { "Общий", "Совпадение файлов требуется у всех игроков.", accent },
    localMod = { "Локальный", "Этот мод пропускается при сверке с хостом.", ice },
    solo = { "Одиночный", "Работает только в одиночной игре. При сверке пропускается.", muted },
}

local function scopeFor(row)
    return scopes[row.scope == "local" and "localMod" or row.scope] or { "—", "", muted }
end

local function renderCover(view, widgets, row)
    if widgets.iconPath == row.icon and widgets.coverId == row.id then return end
    widgets.iconPath, widgets.coverId = row.icon, row.id
    local loaded = false
    if row.icon then
        loaded = pcall(function()
            widgets.image:SetBrushFromTexture(loadTexture(view.world, row.icon), false)
        end)
    end
    show(widgets.image, loaded)
    show(widgets.monogram, not loaded)
    set(widgets.monogram, row.id:sub(1, 1):upper())
end

local function action(view, item, active, callback)
    show(item.widget, active)
    item.widget:SetBackgroundColor(controlColor)
    if active then view.actions[#view.actions + 1] = { widget = item.widget, run = callback } end
end

local releases = {
    checking = "Проверка GitHub…",
    current = "Установлена актуальная версия",
    downloading = "Загрузка обновления…",
    ready = "Обновление скачано. Оно применится после выхода.",
    error = "GitHub недоступен или возникла ошибка.",
}

function panel.render(view, catalog, session, state, handlers)
    view.actions = {}
    local pageCount = math.max(1, math.ceil(#catalog.rows / #view.rows))
    state.page = (state.page - 1) % pageCount + 1
    set(view.version, "v" .. state.version)
    action(view, view.close, true, handlers.close)
    local release = state.release == "available" and ("Доступна версия " .. state.nextVersion)
        or releases[state.release] or releases.checking
    set(view.releaseText, release, state.release == "available" and accent or muted)
    set(view.update.label, state.release == "error" and "Проверить" or "Обновить")
    action(view, view.update, state.manage and (state.release == "available" or state.release == "error"), handlers.update)

    local check = "Кооп  ·  " .. session.code .. "  ·  Общих: " .. session.shared
    local tone = ice
    if session.match == "match" then
        check, tone = check .. "  ·  Совпадает с хостом", green
    elseif session.match == "mismatch" then
        check, tone = check .. "  ·  " .. (session.issue or "Набор хоста отличается"), red
    elseif session.match == "invalid" or session.match == "unknown" then
        check, tone = check .. "  ·  Проверьте файл хоста", accent
    end
    if session.errors > 0 then check, tone = "Кооп  ·  Ошибка в наборе модов", red end
    set(view.sessionLabel, check, tone)
    local heading = #catalog.rows > 0 and ("Моды   " .. #catalog.rows .. (pageCount > 1 and ("   ·   " .. state.page .. "/" .. pageCount) or "")) or "Нет модов в папке Mods"
    set(view.heading, heading)

    local detail
    for index, widgets in ipairs(view.rows) do
        local row = catalog.rows[(state.page - 1) * #view.rows + index]
        show(widgets.card, row ~= nil)
        if row then
            renderCover(view, widgets, row)
            local scope = scopeFor(row)
            set(widgets.name, clip(row.name, 25) .. (row.version and ("  v" .. row.version) or ""))
            set(widgets.description, clip(row.description, 76))
            local status = row.compat or (row.state == "error" and "Ошибка")
                or (row.pending and "После перезапуска")
                or (row.state == "active" and "Включён" or "Выключен")
            set(widgets.scope, scope[1] .. "  ·  " .. status, row.compat and red or scope[3])
            action(view, widgets.details, true, function() handlers.details(row) end)
            set(widgets.toggle.label, row.enabled and "Выключить" or "Включить")
            action(view, widgets.toggle, state.manage and row.files ~= nil, function() handlers.toggle(row) end)
            if state.detail == row.id then detail = row end
        end
    end
    show(view.more, detail ~= nil)
    if detail then
        local scope = scopeFor(detail)
        set(view.detailTitle, detail.name .. (detail.author and ("  ·  " .. detail.author) or ""))
        local body = scope[2]
        if detail.details then body = detail.details .. "\n" .. body end
        set(view.detailBody, body .. "\nMods/" .. detail.id)
    end
    local hint = state.manage and "F6 закрыть   ·   Ctrl+Tab выбор   ·   Ctrl+Enter действие"
        or "F6 закрыть   ·   Переключение модов в главном меню"
    if #catalog.external > 0 then hint = hint .. "\nВнешние UE4SS-моды сверяются отдельно." end
    set(view.keys, state.notice or hint)
    action(view, view.previous, pageCount > 1, function() handlers.turn(-1) end)
    action(view, view.nextPage, pageCount > 1, function() handlers.turn(1) end)
    state.selected = math.min(state.selected or 0, #view.actions)
    if state.selected > 0 then
        view.actions[state.selected].widget:SetBackgroundColor(edge)
    end
end

function panel.choose(view, state)
    if #view.actions == 0 then return end
    if state.selected > 0 then view.actions[state.selected].widget:SetBackgroundColor(controlColor) end
    state.selected = state.selected % #view.actions + 1
    view.actions[state.selected].widget:SetBackgroundColor(edge)
end

function panel.click(view)
    for _, item in ipairs(view.actions) do
        if item.widget:IsHovered() then item.run(); return end
    end
end

function panel.activate(view, state)
    local selected = view.actions[state.selected]
    if selected then selected.run() end
end

return panel
