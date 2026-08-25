-- The fame window. paparazzi.lua builds the view, this file paints it.
-- One Selectable per row is the hover target and every cell is painted over it
-- with the window draw list. Columns are measured from their own content.

local imgui = require('imgui');
local theme = require('theme');

local M = {};

M.S = { open = { false } };

function M.Toggle()
    M.S.open[1] = not M.S.open[1];
end

function M.IsOpen()
    return M.S.open[1] == true;
end

local GAP = 26;
local EDGE = 8;

local HEADERS = { 'REGION', 'LVL', 'POINTS', 'NPC', 'LOCATION', 'CHECKED' };

local NL = string.char(10);

local HEADER_HINTS = {
    [3] = table.concat({
        'Your raw score, where the checker gives one.',
        '? = this checker can say, but has not been asked',
        '- = this checker never gives a number',
    }, NL),
    [2] = table.concat({
        '6 = read from the checker',
        '6+ = at least this, proven by your quest log',
        '? = nothing known yet',
    }, NL),
    [6] = table.concat({
        'When the checker last answered.',
        'Yellow = the checker can tell you more than is known.',
        'Never = not asked yet.',
    }, NL),
};

local HINT_MARK = '(?)';

-- A draw-list cell is not a widget, so hover is a cursor-against-rect test.
local function hint_at(dl, hx, hy, text)
    dl:AddText({ hx, hy }, imgui.GetColorU32(theme.col.textFaint), HINT_MARK);
    local mx, my = imgui.GetMousePos();
    if (type(mx) == 'number') and (type(my) == 'number')
        and (mx >= hx) and (mx <= hx + imgui.CalcTextSize(HINT_MARK))
        and (my >= hy) and (my <= hy + imgui.GetTextLineHeight()) then
        imgui.SetTooltip(text);
    end
end

local function region_label(row)
    local label = row.name;
    for _, town in ipairs(row.tails or {}) do
        label = label .. ' / ' .. town;
    end
    return label;
end

local function location_text(zone, pos)
    return ('%s (%s)'):format(zone, pos);
end

-- One flat cell list per line, built before measuring. kind 'row' carries the
-- viewmodel row for colors and the tooltip.
local function build_lines(view)
    local lines = {};
    for _, row in ipairs(view.rows) do
        local lv = (row.level_text == '?') and '?'
            or (row.level_text .. '/' .. row.max);
        -- ? = a score this checker can give and has not. - = it never gives one.
        local pts = row.pts_possible and '?' or '-';
        if row.pts then
            pts = tostring(row.pts);
        elseif row.pair then
            pts = ('%d w/%s'):format(row.pair, row.partner);
        end
        -- A second checker for the same fame goes in the row tooltip, not its own row.
        local line = {
            kind = 'row', row = row,
            cells = {
                region_label(row), lv, pts, row.npc,
                location_text(row.zone, row.pos),
                row.checked or 'Never',
            },
        };
        if row.also and (#row.also > 0) then
            local tips = {};
            for _, a in ipairs(row.also) do
                tips[#tips + 1] = ('Also answers in %s: %s (%s)'):format(a.zone, a.npc, a.pos);
            end
            line.npcHint = table.concat(tips, NL);
        end
        lines[#lines + 1] = line;
    end
    return lines;
end

local function measure(lines)
    local mark = imgui.CalcTextSize(' ' .. HINT_MARK);
    local w = {};
    for i = 1, 6 do
        w[i] = imgui.CalcTextSize(HEADERS[i]) + (HEADER_HINTS[i] and mark or 0);
    end
    for _, line in ipairs(lines) do
        for i = 1, 6 do
            local cw = imgui.CalcTextSize(line.cells[i]);
            if (i == 4) and line.npcHint then cw = cw + mark; end
            if (cw > w[i]) then w[i] = cw; end
        end
    end
    local x = { EDGE };
    for i = 2, 6 do x[i] = x[i - 1] + w[i - 1] + GAP; end
    return x, x[6] + w[6] + EDGE;
end

-- Cells are painted over the Selectable's rect, centered against the rect
-- rather than its top edge.
local function begin_row(id, width, stripe, hover)
    imgui.PushStyleColor(ImGuiCol_Header, theme.col.rowEven);
    imgui.PushStyleColor(ImGuiCol_HeaderHovered, hover and theme.col.rowHover or theme.col.rowEven);
    imgui.PushStyleColor(ImGuiCol_HeaderActive, theme.col.rowEven);
    imgui.Selectable(id, false, 0, { width, imgui.GetTextLineHeight() + theme.ROW_GAP });
    imgui.PopStyleColor(3);

    local minX, minY = imgui.GetItemRectMin();
    local maxX, maxY = imgui.GetItemRectMax();
    local dl = imgui.GetWindowDrawList();
    if stripe then
        dl:AddRectFilled({ minX, minY }, { maxX, maxY }, imgui.GetColorU32(theme.col.rowOdd));
    end
    local textY = minY + math.floor(((maxY - minY) - imgui.GetTextLineHeight()) / 2);
    return dl, minX, textY;
end

local function DrawHeader(x, width)
    local dl, minX, textY = begin_row('##pzhdr', width, false, false);
    local faint = imgui.GetColorU32(theme.col.textFaint);
    for i = 1, 6 do
        dl:AddText({ minX + x[i], textY }, faint, HEADERS[i]);
        if HEADER_HINTS[i] then
            hint_at(dl, minX + x[i] + imgui.CalcTextSize(HEADERS[i] .. ' '), textY, HEADER_HINTS[i]);
        end
    end
end

local function DrawLine(line, x, width, stripe)
    local row = line.row;
    local dl, minX, textY = begin_row('##pzrow_' .. row.key, width, stripe, true);
    local dim = imgui.GetColorU32(theme.col.textDim);

    dl:AddText({ minX + x[1], textY }, imgui.GetColorU32(theme.RegionColor(row.key)), line.cells[1]);

    if (row.level_text == '?') then
        dl:AddText({ minX + x[2], textY }, imgui.GetColorU32(theme.col.textFaint), '?');
    else
        dl:AddText({ minX + x[2], textY }, imgui.GetColorU32(theme.col.text), row.level_text);
        local lw = imgui.CalcTextSize(row.level_text);
        dl:AddText({ minX + x[2] + lw, textY }, imgui.GetColorU32(theme.col.textFaint), '/' .. row.max);
    end

    if (line.cells[3] == '-') or (line.cells[3] == '?') then
        dl:AddText({ minX + x[3], textY }, imgui.GetColorU32(theme.col.textFaint), line.cells[3]);
    else
        dl:AddText({ minX + x[3], textY }, dim, line.cells[3]);
    end

    dl:AddText({ minX + x[4], textY }, imgui.GetColorU32(theme.col.text), line.cells[4]);
    if line.npcHint then
        hint_at(dl, minX + x[4] + imgui.CalcTextSize(line.cells[4] .. ' '), textY, line.npcHint);
    end
    dl:AddText({ minX + x[5], textY }, dim, line.cells[5]);

    local checkedCol = theme.col.never;
    if row.checked then
        checkedCol = row.visit and theme.col.caution or theme.col.textDim;
    end
    dl:AddText({ minX + x[6], textY }, imgui.GetColorU32(checkedCol), line.cells[6]);
end

local HINT_TEXT = {
    zone_first    = 'Zone once to see fame levels.',
    nothing_known = 'Nothing known yet. Do a quest or visit a fame NPC.',
    zone_refresh  = 'Zone once to bring these up to date.',
};

local function DrawHint(hint)
    local color = (hint == 'zone_refresh') and theme.col.caution or theme.col.textDim;
    imgui.TextColored(color, HINT_TEXT[hint]);
end

local function DrawBody(view)
    -- The grid draws even when nothing is known: a row of ? still names the checker.
    local lines = build_lines(view);
    local x, width = measure(lines);

    if view.hint then DrawHint(view.hint); end

    DrawHeader(x, width);
    local stripe = false;
    for _, line in ipairs(lines) do
        DrawLine(line, x, width, stripe);
        stripe = not stripe;
    end
end

function M.Draw(view)
    local pushed = theme.Push();
    if (not M.S.open[1]) then
        theme.Pop(pushed);
        return;
    end

    -- Three hashes: with two the version joins the id and a bump orphans the saved
    -- position. No size is set, so a new window auto-fits and then it is the user's.
    local title = ('paparazzi v%s###pzmain'):format(addon.version or '');
    if imgui.Begin(title, M.S.open, 0) then
        DrawBody(view);
    end
    imgui.End();
    theme.Pop(pushed);
end

return M;
