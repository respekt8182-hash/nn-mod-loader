local panel = {}
local references

local function color(r, g, b, a)
    local function linear(value)
        return (value / 255) <= 0.04045 and value / 3294.6 or ((value / 255 + 0.055) / 1.055) ^ 2.4
    end
    return { R = linear(r), G = linear(g), B = linear(b), A = a or 1 }
end

local ink = color(244, 239, 226)
local muted = color(176, 183, 173)
local amber = color(253, 192, 101)
local green = color(146, 216, 164)
local red = color(255, 156, 141)
local edge = color(117, 100, 75)
local body = color(21, 26, 25, 0.98)
local strip = color(39, 46, 42)

local function margin(left, top, right, bottom)
    return { Left = left, Top = top, Right = right, Bottom = bottom }
end

local function create(className, outer)
    local class = StaticFindObject("/Script/UMG." .. className)
    assert(class:IsValid(), "Missing widget class " .. className)
    local widget = StaticConstructObject(class, outer)
    assert(widget:IsValid(), "Cannot construct " .. className)
    return widget
end

local function setColor(widget, value)
    widget:SetColorAndOpacity({ SpecifiedColor = value, ColorUseRule = 0 })
end

local function text(parent, value, size, shade)
    local widget = create("TextBlock", parent)
    local font = widget.Font
    font.Size = size
    widget:SetFont(font)
    setColor(widget, shade)
    widget:SetText(FText(value))
    return widget
end

local function add(column, widget, bottom)
    column:AddChildToVerticalBox(widget):SetPadding(margin(0, 0, 0, bottom))
end

local function border(parent, shade, padding)
    local widget = create("Border", parent)
    widget:SetBrushColor(shade)
    widget:SetPadding(padding)
    return widget
end

local function hold(root)
    if not references or not references:IsValid() then
        local class = StaticFindObject("/Script/Engine.ObjectReferencer")
        local outer = StaticFindObject("/Engine/Transient")
        local flags = EObjectFlags.RF_Transient | EObjectFlags.RF_MarkAsRootSet
        references = StaticConstructObject(class, outer, FName("NNModLoaderPanelReferences"), flags)
        assert(references:IsValid(), "Cannot retain mod panel")
    end
    references.ReferencedObjects = root and { root } or {}
end

function panel.open(world)
    local viewport = FindFirstOf("GameViewportSubsystem")
    assert(viewport:IsValid(), "GameViewportSubsystem unavailable")
    local root = create("SizeBox", world)
    root:SetVisibility(4)
    root:SetWidthOverride(620)
    local frame = border(root, edge, margin(1, 2, 1, 1))
    root:SetContent(frame)
    local surface = border(frame, body, margin(22, 16, 22, 15))
    frame:SetContent(surface)
    local column = create("VerticalBox", surface)
    surface:SetContent(column)

    add(column, text(column, "NN Mod Loader", 32, ink), 6)
    local counts = text(column, "", 16, muted)
    add(column, counts, 14)
    local card = border(column, strip, margin(12, 8, 12, 8))
    local session = create("VerticalBox", card)
    card:SetContent(session)
    local code = text(session, "", 19, amber)
    local compare = text(session, "", 15, muted)
    add(session, code, 3)
    add(session, compare, 0)
    add(column, card, 14)
    local heading = text(column, "", 15, muted)
    add(column, heading, 6)
    local rows = {}
    for index = 1, 6 do
        local line = border(column, strip, margin(11, 5, 11, 5))
        local row = create("HorizontalBox", line)
        line:SetContent(row)
        local title = text(row, "", 17, ink)
        local status = text(row, "", 15, muted)
        row:AddChildToHorizontalBox(title):SetSize({ Value = 1, SizeRule = 1 })
        row:AddChildToHorizontalBox(status)
        add(column, line, 4)
        rows[index] = { line = line, title = title, status = status }
    end
    local tip = text(column, "", 15, muted)
    add(column, tip, 8)
    local keys = text(column, "", 15, amber)
    add(column, keys, 0)

    local slot = {
        Anchors = { Minimum = { X = 1, Y = 0 }, Maximum = { X = 1, Y = 0 } },
        Alignment = { X = 1, Y = 0 },
        Offsets = margin(-24, 24, 0, 0),
        ZOrder = 10020,
        bAutoRemoveOnWorldRemoved = true,
    }
    hold(root)
    if not viewport:AddWidget(root, slot) then
        hold(nil)
        error("Could not attach mod panel")
    end
    return { root = root, viewport = viewport, counts = counts, code = code, compare = compare,
        heading = heading, rows = rows, tip = tip, keys = keys }
end

function panel.visible(view)
    return view and view.root:IsValid() and view.viewport:IsValid() and view.viewport:IsWidgetAdded(view.root)
end

function panel.close(view)
    if panel.visible(view) then view.viewport:RemoveWidget(view.root) end
    hold(nil)
end

local matchText = {
    match = { "Общие моды совпадают с файлом хоста", green },
    mismatch = { "Общие моды или версия отличаются от файла хоста", red },
    invalid = { "Файл хоста повреждён или содержит ошибки", red },
    unknown = { "Не удалось определить сборку игры для сверки", amber },
}

local function clip(value, size)
    local offset = utf8.offset(value, size + 1)
    return offset and value:sub(1, offset - 1) .. "…" or value
end

function panel.render(view, catalog, session, page)
    local items = {}
    for _, row in ipairs(catalog.rows) do items[#items + 1] = row end
    for _, row in ipairs(catalog.external) do items[#items + 1] = row end
    local pageCount = math.max(1, math.ceil(#items / #view.rows))
    page = (page - 1) % pageCount + 1
    view.counts:SetText(FText(string.format("Активно %d   •   Общих %d   •   Внешних %d   •   Ошибок %d",
        session.active, session.shared, #catalog.external, session.errors)))
    view.code:SetText(FText("Код набора   " .. session.code))
    local comparison = matchText[session.match]
    if session.errors > 0 then comparison = { "Ошибки загрузки. Подробности в UE4SS.log.", red } end
    if not session.saved then comparison = { "Не удалось сохранить Mods/NN-session.txt", red } end
    comparison = comparison or { "Файл набора  ·  Mods/NN-session.txt", muted }
    view.compare:SetText(FText(comparison[1]))
    setColor(view.compare, comparison[2])
    view.heading:SetText(FText(string.format("МОДЫ   %d / %d", page, pageCount)))

    for index, widgets in ipairs(view.rows) do
        local row = items[(page - 1) * #view.rows + index]
        widgets.line:SetVisibility(row and 4 or 1)
        if row then
            local title = clip(row.name, row.version and 30 or 44)
            if row.version then title = title .. "  v" .. row.version end
            widgets.title:SetText(FText(title))
            local status, tone
            if row.state == "error" then
                status, tone = "Ошибка", red
            elseif row.state == "disabled" then
                status, tone = "Отключён", muted
            elseif row.state == "external" then
                status, tone = "UE4SS", muted
            elseif row.scope == "shared" then
                status, tone = "Активен · общий", green
            else
                status, tone = "Активен · локальный", green
            end
            widgets.status:SetText(FText(status))
            setColor(widgets.status, tone)
        end
    end
    local hint = #items == 0 and "Распакуйте мод в папку Mods и перезапустите игру." or ""
    if #catalog.external > 0 then hint = "Внешние UE4SS-моды сверяются отдельно." end
    view.tip:SetText(FText(hint))
    view.tip:SetVisibility(hint ~= "" and 4 or 1)
    view.keys:SetText(FText(pageCount > 1 and "Ctrl + ← / →   Страницы       F6   Закрыть" or "F6   Закрыть"))
    return page
end

return panel
