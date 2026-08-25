--[[
* Addons - Copyright (c) 2026 Ashita Development Team
* Contact: https://www.ashitaxi.com/
* Contact: https://discord.gg/Ashita
*
* This file is part of Ashita.
*
* Ashita is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* Ashita is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with Ashita.  If not, see <https://www.gnu.org/licenses/>.
--]]

addon.name    = 'paparazzi';
addon.author  = 'AddonsXI';
addon.version = '1.0.0';
addon.link    = 'https://github.com/AddonsXI';
addon.desc    = 'Tracks your fame and reputation in every region and announces when a level goes up.';

require('common');
local chat = require('chat');
local cfglib = require('settings');
local bit = require('bit');
local ui = require('ui');

local MAX_LEVEL = 9;

-- One region's fame is a u16 on the server. Above this is corruption.
local MAX_POINTS = 65535;

-- Jeuno and the recovered pair are sums, so both run past one region's ceiling.
local MAX_TOTAL_POINTS = 3 * MAX_POINTS;

-- These thresholds live in the client, not the server.
local RANK_POINTS = T{ 0, 50, 125, 225, 325, 425, 488, 550, 613 };

-- Abyssea: six levels, ten points apart.
local ABYSSEA_POINTS = T{ 0, 10, 20, 30, 40, 50 };

local ABYSSEA_ZONE = T{
    abyssea_konschtat  = 15,
    abyssea_tahrongi   = 45,
    abyssea_la_theine  = 132,
    abyssea_attohwa    = 215,
    abyssea_misareaux  = 216,
    abyssea_vunkerl    = 217,
    abyssea_altepa     = 218,
    abyssea_uleguerand = 253,
    abyssea_grauberg   = 254,
};

local function ladder(region)
    if region and ABYSSEA_ZONE[region] then return ABYSSEA_POINTS; end
    return RANK_POINTS;
end

local function max_level(region)
    return #ladder(region);
end

local function level_for_points(pts, region)
    local ranks = ladder(region);
    local lvl = 1;
    for i = 1, #ranks do
        if (pts >= ranks[i]) then lvl = i; end
    end
    return lvl;
end

local REGIONS = T{
    { key = 'sandoria',      name = "San d'Oria",    color = 76 },  -- Tomato
    { key = 'bastok',        name = 'Bastok',        color = 71 },  -- RoyalBlue
    { key = 'windurst',      name = 'Windurst',      color = 69,             -- Yellow
      tail = { 'Kazham', 'Mhaura' } },
    { key = 'jeuno',         name = 'Jeuno',         color = 73 },  -- Violet
    { key = 'norg',          name = 'Norg',          color = 83 },  -- SpringGreen
    { key = 'rabao_selbina', name = 'Rabao',         color = 8,              -- Coral
      tail = { 'Selbina' } },
    -- optional: hide the row until it resolves. family: checking any member reveals all.
    { key = 'adoulin',       name = 'Adoulin',       color = 82, optional = true },
    -- Aht Urhgan has no fame system.

    -- Nine Abyssea zones, one color, one family.
    { key = 'abyssea_konschtat',  name = 'Abyssea-Konschtat',  color = 6, family = 'abyssea' },
    { key = 'abyssea_la_theine',  name = 'Abyssea-La Theine',  color = 6, family = 'abyssea' },
    { key = 'abyssea_tahrongi',   name = 'Abyssea-Tahrongi',   color = 6, family = 'abyssea' },
    { key = 'abyssea_attohwa',    name = 'Abyssea-Attohwa',    color = 6, family = 'abyssea' },
    { key = 'abyssea_misareaux',  name = 'Abyssea-Misareaux',  color = 6, family = 'abyssea' },
    { key = 'abyssea_vunkerl',    name = 'Abyssea-Vunkerl',    color = 6, family = 'abyssea' },
    { key = 'abyssea_altepa',     name = 'Abyssea-Altepa',     color = 6, family = 'abyssea' },
    { key = 'abyssea_uleguerand', name = 'Abyssea-Uleguerand', color = 6, family = 'abyssea' },
    { key = 'abyssea_grauberg',   name = 'Abyssea-Grauberg',   color = 6, family = 'abyssea' },
};

-- GATES indexes regions by this list, not display order. Must match REGION_IDX
-- in tools/paparazzi-gates.lua: append only, never reorder.
local REGION_KEYS = T{
    'sandoria', 'bastok', 'windurst', 'jeuno',
    'kazham', 'norg', 'rabao_selbina', 'aht_urhgan',
};

local MIRRORS = T{ kazham = 'windurst', mhaura = 'windurst' };

-- The pair figure covers two regions; each names the other half.
local PARTNER = { bastok = 'Windurst', windurst = 'Bastok' };

local CHECKERS = T{
    sandoria      = { npc = 'Namonutice',      zone = "Southern San d'Oria", pos = 'K-6'  },
    bastok        = { npc = 'Flaco',           zone = 'Port Bastok',         pos = 'E-6'  },
    -- also: a second place the same fame reads. Kazham answers for Windurst.
    windurst      = { npc = 'Zabirego-Hajigo', zone = 'Windurst Waters N',   pos = 'F-10',
                      also = { { npc = 'Ney Hiparujah', zone = 'Kazham', pos = 'I-11' } } },
    jeuno         = { npc = 'Mendi',           zone = 'Lower Jeuno',         pos = 'H-8'  },
    rabao_selbina = { npc = 'Waylea',          zone = 'Rabao',               pos = 'G-9'  },
    -- Ghebi Damomohe is not a Norg checker. He reads the price of rice balls off a
    -- lookup table, not fame dialogue.
    norg          = { npc = 'Vaultimand',      zone = 'Norg',                pos = 'H-8'  },
    adoulin       = { npc = 'Iyvah Halohm',    zone = 'Eastern Adoulin',     pos = 'G-8'  },

    abyssea_konschtat  = { npc = 'Flaco',           zone = 'Abyssea-Konschtat',  pos = 'I-13' },
    abyssea_la_theine  = { npc = 'Namonutice',      zone = 'Abyssea-La Theine',  pos = 'E-3'  },
    abyssea_tahrongi   = { npc = 'Zabirego-Hajigo', zone = 'Abyssea-Tahrongi',   pos = 'H-12' },
    abyssea_attohwa    = { npc = 'Mendi',           zone = 'Abyssea-Attohwa',    pos = 'G-10' },
    abyssea_misareaux  = { npc = 'Izabele',         zone = 'Abyssea-Misareaux',  pos = 'K-7'  },
    abyssea_vunkerl    = { npc = 'Gulemont',        zone = 'Abyssea-Vunkerl',    pos = 'F-4'  },
    abyssea_altepa     = { npc = 'Honoi-Gomoi',     zone = 'Abyssea-Altepa',     pos = 'K-5'  },
    abyssea_uleguerand = { npc = 'Magriffon',       zone = 'Abyssea-Uleguerand', pos = 'G-11' },
    abyssea_grauberg   = { npc = 'Parnika',         zone = 'Abyssea-Grauberg',   pos = 'D-14' },
};

--[[ Checker events arrive on two packets:
       0x032, no parameters:   zone u16 0x0A, event u16 0x0C
       0x034, with parameters: param1 u32 0x08, zone u16 0x2A, event u16 0x2C
     Event ids are zone scoped, so the key is always the pair. ]]
local LEVEL_EVENTS = T{
    -- Abyssea-Konschtat: one event per tier. 281 is level 1, 286 is level 6.
    [15]  = { region = 'abyssea_konschtat', base = 280 },
    [217] = { region = 'abyssea_vunkerl',   base = 1091 },
    [236] = { region = 'bastok',        base = 210 },
    [238] = { region = 'windurst',      base = 687, nine = 784 },
    [252] = { region = 'norg',          base = 99  },
    [247] = { region = 'rabao_selbina', base = 56  },
    -- Kazham reads Windurst fame.
    [250] = { region = 'windurst',      base = 251 },
};

local POINT_EVENTS = T{
    [230] = { region = 'sandoria', event = 31 },
    [245] = { region = 'jeuno',    event = 82 },
    [218] = { region = 'abyssea_altepa',     event = 331 },
    [253] = { region = 'abyssea_uleguerand', event = 348 },
};

-- Adoulin passes imprimaturs first, fame second: level is parameter two, 0x0C.
local LEVEL_PARAM_EVENTS = T{
    [257] = { region = 'adoulin', event = 562, offset = 0x0C },
};

-- Longest match wins: some levels' phrasing prefixes another's. Zone guards stop
-- Abyssea's reused names writing a city reading. Checked by tools/fame-anchors.js.
local DIALOGUE = T{
    bastok = {
        npc = 'Flaco',
        zone = 236,
        levels = {
            [1] = {'some kind of snail'},
            [2] = {'sounds familiar'},
            [3] = {'not doing too bad'},
            [4] = {'quite a few people are talking'},
            [5] = {'a lot of people know'},
            [6] = {'most everyone in this country'},
            [7] = {'look so surprised'},
            [8] = {'hero to the people of bastok'},
            [9] = {'since you started off here in bastok'},
        },
    },
    sandoria = {
        npc = 'Namonutice',
        zone = 230,
        levels = {
            [1] = {'never heard that name'},
            [2] = {'might have heard that name'},
            [3] = {'a name i often hear'},
            [4] = {'well known in these parts'},
            [5] = {'famous in our kingdom'},
            [6] = {'would venture'},
            [7] = {'practically all of the kingdom'},
            [8] = {'every infant in his cradle'},
            [9] = {"isn't a soul in the kingdom"},
        },
    },
    jeuno = {
        npc = 'Mendi',
        zone = 245,
        levels = {
            [1] = {'somebody in your little hometown'},
            [2] = {'name is vaguely familiar'},
            [3] = {'travelers in a tavern talk about you'},
            [4] = {'hear your name mentioned quite often'},
            [5] = {'good deal of people here in jeuno'},
            [6] = {'growing reputation precedes you'},
            [7] = {'literally everyone in jeuno knows your name'},
            [8] = {'synonymous with courage and sacrifice'},
            [9] = {'emerged as a hero to the people of jeuno'},
        },
    },
    rabao_selbina = {
        npc = 'Waylea',
        zone = 247,
        levels = {
            [1] = {'is that somebody famous'},
            [2] = {'vague memory of hearing that name'},
            [3] = {'building yourself a good reputation'},
            [4] = {'once or twice around these parts'},
            [5] = {'comes up quite a lot in conversation'},
            [6] = {'hardly a soul in all of rabao'},
            [7] = {'start making appointments'},
            [8] = {'endeavors in neighboring countries'},
            [9] = {'to think you would go on to achieve such glory'},
        },
    },
    norg = {
        npc = 'Vaultimand',
        zone = 252,
        levels = {
            [1] = {'one puny ant'},
            [2] = {'me line of work'},
            [3] = {'wait a minute, i remember you'},
            [4] = {'measly insect'},
            [5] = {"talkin' to me mateys"},
            [6] = {'hardly a soul in norg'},
            [7] = {"household name 'round norg"},
            [8] = {'some sorta legend'},
            [9] = {"next t'our leader"},
        },
    },
    windurst = {
        npc = 'Zabirego-Hajigo',
        zone = 238,
        levels = {
            [1] = {'never heard that name before'},
            [2] = {'some other'},
            [3] = {'starting to talk about'},
            [4] = {'over their dinners'},
            [5] = {"aren't many windurstians"},
            [6] = {'living in a hole'},
            [7] = {"isn't a soul in all of windurst"},
            [8] = {"a day doesn't go by"},
            [9] = {'honored to have the hero'},
        },
    },

    -- Kazham speaks Windurst's level in its own words.
    kazham = {
        npc = 'Ney Hiparujah',
        zone = 250,
        levels = {
            [1] = {'waltzes through our village gates'},
            [2] = {'might have heard that name somewherrre'},
            [3] = {'hearing your name more often lately'},
            [4] = {'telling everybody about my new friend'},
            [5] = {'long time no see'},
            [6] = {"person in this village who doesn't know"},
            [7] = {'heading out on anotherrr dangerous mission'},
            [8] = {'you are one smooth cat'},
            [9] = {'stretches from here to windurst'},
        },
    },

    -- From the client's dialogue files, checked by tools/fame-lab/check-anchors.js.
    -- Misareaux and Vunkerl share all six lines, and seven names are also city
    -- checkers, so the zone guard identifies these rather than the name.
    abyssea_konschtat = {
        npc = 'Flaco',
        zone = 15,
        levels = {
            [1] = {"that's a name i haven't heard before"},
            [2] = {'bungling about camp'},
            [3] = {'i hear your name here and there'},
            [4] = {'a fairly popular topic around camp'},
            [5] = {'always a pleasure'},
            [6] = {'of the resistance'},
        },
    },
    abyssea_la_theine = {
        npc = 'Namonutice',
        zone = 132,
        levels = {
            [1] = {'no, never heard that name'},
            [2] = {'i might have heard that name before'},
            [3] = {'that is a name i often hear'},
            [4] = {'you have become well known in these parts'},
            [5] = {'famous among the community of survivors'},
            [6] = {'taken refuge in the plateau'},
        },
    },
    abyssea_tahrongi = {
        npc = 'Zabirego-Hajigo',
        zone = 45,
        levels = {
            [1] = {'never heard of'},
            [2] = {'third minister of the manustery'},
            [3] = {'managed put a face to the name'},
            [4] = {'taken quite a liking to you'},
            [5] = {'the makings of your own little'},
            [6] = {'what a rare treataru'},
        },
    },
    abyssea_attohwa = {
        npc = 'Mendi',
        zone = 215,
        levels = {
            [1] = {"well, i've never heard of you"},
            [2] = {'few in the chasm have heard of you'},
            [3] = {'people here in camp talking about you'},
            [4] = {'i hear your name mentioned quite often'},
            [5] = {'a good deal of people here in camp know about you'},
            [6] = {'synonymous with courage and sacrifice'},
        },
    },
    abyssea_misareaux = {
        npc = 'Izabele',
        zone = 216,
        levels = {
            [1] = {"that's no name i've ever heard"},
            [2] = {'i might have heard the name somewhere before'},
            [3] = {"that is a name i'm familiar with"},
            [4] = {'i hear your name quite often these days'},
            [5] = {'hard pressed to find one among us'},
            [6] = {'quite the celebrity among the survivors'},
        },
    },
    abyssea_vunkerl = {
        npc = 'Gulemont',
        zone = 217,
        levels = {
            [1] = {"that's no name i've ever heard"},
            [2] = {'i might have heard the name somewhere before'},
            [3] = {"that is a name i'm familiar with"},
            [4] = {'i hear your name quite often these days'},
            [5] = {'hard pressed to find one among us'},
            [6] = {'quite the celebrity among the survivors'},
        },
    },
    abyssea_altepa = {
        npc = 'Honoi-Gomoi',
        zone = 218,
        levels = {
            [1] = {'never heard of you'},
            [2] = {'i might have heard that name somewhere'},
            [3] = {'heard the occasional rumor aboutaru you'},
            [4] = {'won you quite a few fans around camp'},
            [5] = {'made quite a name for yourself'},
            [6] = {'of the desert'},
        },
    },
    abyssea_uleguerand = {
        npc = 'Magriffon',
        zone = 253,
        levels = {
            [1] = {"can't say i've ever heard that name"},
            [2] = {'may have overheard a person mention'},
            [3] = {'a name i heard just this past day'},
            [4] = {'quite the talk of the range'},
            [5] = {'ah, greetings'},
            [6] = {'completely eclipsed yours truly'},
        },
    },
    abyssea_grauberg = {
        npc = 'Parnika',
        zone = 254,
        levels = {
            [1] = {"i don't have time to waste on strangers"},
            [2] = {"i might've heard that name somewhere before"},
            [3] = {"i've heard the odd tale about you"},
            [4] = {'always a pleasure speaking with you'},
            [5] = {"wondering when you'd next pay a visit"},
            [6] = {'your visit does me great honor'},
        },
    },
};

-- [area][quest id] = {region index, level}. An accepted quest proves that level.
-- Generated by tools/paparazzi-gates.lua.
local GATES = {
    bastok = {[0]={2,1},[1]={2,1},[2]={2,1},[3]={2,3},[4]={2,1},[5]={2,2},[6]={2,1},[7]={2,3},
        [8]={6,1},[9]={2,1},[10]={2,2},[11]={2,1},[12]={2,1},[13]={2,1},[14]={2,1},[15]={2,1},
        [16]={2,1},[17]={2,2},[18]={2,3},[19]={2,2},[20]={2,3},[21]={2,1},[22]={2,2},[23]={2,2},
        [24]={2,2},[25]={2,2},[26]={2,4},[27]={2,5},[29]={2,1},[30]={2,3},[31]={2,2},[32]={2,3},
        [33]={2,4},[34]={2,4},[35]={2,3},[36]={2,1},[37]={2,1},[38]={2,1},[39]={2,1},[40]={2,3},
        [41]={2,1},[42]={2,3},[43]={2,5},[44]={2,1},[45]={2,1},[46]={2,2},[47]={2,3},[48]={6,2},
        [49]={2,4},[50]={2,1},[51]={2,1},[52]={2,1},[53]={2,1},[54]={2,1},[55]={2,1},[56]={2,1},
        [60]={2,1},[61]={2,6},[62]={2,6},[63]={2,6},[64]={2,5},[65]={2,1},[70]={2,6},[71]={2,1},
        [72]={2,2},[73]={6,4},[75]={2,3},[76]={2,2},[77]={2,4},[78]={2,5},[79]={2,3},[80]={2,4},
        [81]={2,5},[83]={2,3},[84]={2,1},[86]={2,5},[88]={2,1},[89]={2,1},[90]={2,1},[91]={2,1}},
    jeuno = {[0]={4,1},[1]={4,4},[2]={4,5},[3]={4,5},[4]={4,1},[6]={4,4},[7]={4,4},[8]={4,4},
        [9]={4,2},[10]={4,2},[13]={4,4},[14]={4,5},[15]={4,1},[16]={4,4},[17]={4,3},[18]={4,4},
        [21]={4,5},[22]={4,4},[23]={4,4},[24]={4,4},[25]={4,2},[27]={4,1},[28]={4,1},[29]={4,1},
        [30]={4,1},[42]={4,3},[43]={4,1},[44]={4,1},[45]={4,1},[46]={4,1},[47]={4,1},[48]={4,1},
        [66]={4,6},[74]={4,3},[75]={4,3},[77]={4,1},[91]={4,1},[93]={4,4},[94]={4,4},[95]={4,1},
        [96]={4,1},[97]={4,1},[98]={4,1},[123]={4,5},[124]={4,5},[128]={4,1},[129]={4,1},
        [130]={4,1},[131]={4,1},[132]={4,1},[166]={4,5},[167]={4,1},[170]={4,1},[179]={4,1}},
    other = {[19]={7,4}},
    outlands = {[1]={5,6},[2]={5,7},[3]={5,6},[6]={5,6},[7]={5,3},[8]={5,6},[9]={5,7},
        [12]={5,6},[15]={5,2},[131]={6,4},[132]={6,4},[133]={6,4},[136]={6,4},[138]={6,3},
        [139]={6,3},[192]={7,4},[193]={7,4},[194]={7,6},[197]={7,2}},
    sandoria = {[0]={1,1},[1]={1,1},[2]={1,1},[3]={1,1},[4]={1,1},[5]={1,1},[6]={1,1},[7]={1,1},
        [8]={1,2},[9]={1,2},[10]={1,1},[11]={1,1},[12]={1,1},[15]={1,2},[16]={1,1},[18]={1,2},
        [20]={1,3},[23]={1,3},[26]={1,2},[27]={1,2},[30]={1,3},[31]={1,3},[58]={1,1},[59]={1,6},
        [60]={1,2},[61]={1,3},[62]={1,4},[63]={1,2},[64]={1,3},[65]={1,4},[66]={1,2},[67]={1,5},
        [68]={1,3},[69]={1,1},[70]={1,4},[71]={1,3},[72]={1,5},[74]={1,4},[77]={1,1},[78]={1,1},
        [79]={1,3},[80]={1,2},[81]={1,1},[82]={1,4},[83]={1,4},[84]={1,1},[85]={1,1},[86]={1,1},
        [87]={1,1},[88]={1,1},[89]={1,1},[93]={1,1},[94]={1,1},[97]={1,1},[100]={1,1},
        [101]={1,1},[103]={1,6},[105]={1,3},[106]={1,3},[107]={1,2},[108]={1,3},[109]={1,4},
        [110]={1,1},[112]={1,8},[117]={1,2}},
    toau = {[0]={8,1},[3]={8,1},[90]={8,1},[91]={8,1},[92]={8,1},[93]={8,1},[94]={8,1},
        [95]={8,1},[96]={8,1},[97]={8,1},[98]={8,1},[99]={8,1}},
    windurst = {[0]={3,1},[1]={3,3},[2]={3,2},[4]={3,3},[5]={3,1},[6]={3,5},[7]={3,1},[8]={3,4},
        [9]={3,6},[10]={3,1},[11]={3,3},[12]={3,4},[13]={3,3},[15]={3,2},[16]={3,3},[17]={3,5},
        [18]={3,4},[19]={3,1},[20]={3,2},[24]={3,1},[25]={3,1},[27]={3,2},[28]={3,1},[29]={3,1},
        [30]={3,1},[31]={3,4},[32]={3,1},[33]={3,2},[34]={3,1},[35]={3,2},[36]={3,1},[39]={3,1},
        [40]={3,1},[42]={3,3},[43]={3,3},[44]={3,3},[45]={3,3},[46]={3,4},[47]={3,6},[50]={3,2},
        [51]={3,1},[52]={3,1},[53]={3,1},[60]={3,1},[62]={3,3},[63]={3,4},[64]={3,4},[65]={3,1},
        [66]={3,1},[67]={3,1},[68]={3,1},[72]={3,1},[73]={3,1},[74]={3,1},[77]={3,6},[78]={3,5},
        [79]={3,8},[80]={3,6},[81]={3,1},[82]={3,1},[84]={3,1},[88]={3,6},[89]={3,1},[90]={3,4},
        [92]={3,5},[93]={3,3}},
};

--[[ Accepting proves the gate; only finishing pays. ToAU's blob is 16 bytes. ]]
local SUBTYPES = T{
    [0x0050] = { area = 'sandoria' }, [0x0090] = { area = 'sandoria', done = true },
    [0x0058] = { area = 'bastok' },   [0x0098] = { area = 'bastok',   done = true },
    [0x0060] = { area = 'windurst' }, [0x00A0] = { area = 'windurst', done = true },
    [0x0068] = { area = 'jeuno' },    [0x00A8] = { area = 'jeuno',    done = true },
    [0x0070] = { area = 'other' },    [0x00B0] = { area = 'other',    done = true },
    [0x0078] = { area = 'outlands' }, [0x00B8] = { area = 'outlands', done = true },
    [0x0080] = { area = 'toau', len = 16 },
    [0x00C0] = { area = 'toau', len = 16, done = true },
};

-- [area][quest id] = {region index, points}. Floor only: repeatable turn ins leave
-- no trace. Generated by tools/paparazzi-rewards.lua.
local REWARDS = {
    ['bastok'] = { [0]={2,10},[1]={6,30},[2]={2,20},[3]={2,30},[4]={2,20},[5]={2,20},[6]={2,20},[7]={2,30},[9]={2,20},[10]={2,30},[11]={2,10},[13]={2,10},[14]={2,10},[15]={2,10},[16]={2,20},[17]={2,20},[18]={2,30},[19]={2,10},[20]={2,30},[21]={2,10},[22]={2,20},[23]={2,20},[24]={2,10},[25]={2,20},[26]={2,40},[27]={2,50},[28]={2,20},[29]={2,20},[30]={2,30},[31]={2,20},[32]={2,16},[33]={2,40},[34]={2,40},[35]={2,30},[36]={2,20},[37]={2,10},[38]={2,20},[39]={2,10},[40]={2,16},[41]={2,10},[42]={2,30},[43]={2,50},[44]={2,20},[45]={2,20},[46]={2,10},[47]={2,30},[48]={6,20},[49]={2,40},[50]={2,0},[51]={2,20},[52]={2,20},[53]={2,20},[54]={2,20},[55]={2,20},[56]={2,20},[57]={2,20},[58]={2,20},[59]={2,20},[60]={6,20},[61]={2,60},[62]={2,70},[63]={2,70},[64]={2,50},[65]={2,20},[66]={2,20},[67]={2,20},[68]={2,20},[69]={2,20},[72]={2,20},[73]={6,20},[74]={2,10},[75]={2,80},[77]={2,40},[78]={2,50},[79]={2,30},[84]={2,0} },
    ['jeuno'] = { [26]={6,50} },
    ['outlands'] = { [4]={3,60},[6]={3,60},[12]={3,60},[13]={3,20},[129]={6,20},[132]={6,40},[135]={6,30},[136]={6,40},[138]={6,30},[139]={6,30},[140]={6,20},[141]={6,20},[142]={6,20},[144]={6,20},[146]={6,20},[147]={6,20} },
    ['sandoria'] = { [0]={1,20},[1]={1,20},[3]={1,20},[4]={1,20},[5]={1,10},[6]={1,20},[7]={1,20},[8]={1,10},[9]={1,20},[10]={1,20},[11]={1,20},[12]={1,20},[15]={1,10},[19]={1,20},[27]={1,20},[29]={1,20},[30]={1,30},[31]={1,30},[58]={1,0},[60]={1,20},[61]={1,30},[62]={1,40},[63]={1,20},[64]={1,30},[65]={1,40},[66]={1,20},[68]={1,30},[71]={1,16},[72]={1,50},[74]={1,40},[75]={1,10},[76]={1,10},[78]={1,10},[79]={1,16},[80]={1,20},[81]={1,10},[84]={1,20},[85]={1,20},[87]={1,20},[88]={1,20},[90]={1,20},[95]={1,20},[97]={1,20},[98]={1,20},[99]={1,20},[100]={1,20},[101]={1,20},[102]={1,20},[105]={1,40},[108]={1,30},[109]={1,40},[113]={1,0},[114]={1,20} },
    ['windurst'] = { [3]={3,30},[4]={3,30},[6]={3,50},[7]={3,20},[10]={3,20},[11]={3,30},[12]={3,40},[13]={3,30},[14]={3,20},[15]={3,20},[16]={3,16},[17]={3,50},[20]={3,20},[23]={3,30},[26]={3,30},[28]={3,10},[30]={3,20},[31]={3,20},[32]={3,20},[33]={3,20},[36]={3,20},[38]={3,20},[40]={3,20},[41]={3,20},[42]={3,30},[45]={3,10},[46]={3,40},[63]={3,40},[64]={3,40},[65]={3,0},[69]={3,20},[70]={3,20},[72]={3,20},[75]={3,20},[76]={3,50},[77]={3,60},[78]={3,60},[80]={3,16},[81]={3,20},[84]={3,20},[85]={3,20},[86]={3,20},[87]={3,20},[92]={3,50},[94]={3,0} },
};

local GREY = 67;

-- Second color table, code 6: the color the player's own name renders in.
local HINT = 6;
-- Shift-JIS right arrow. ASCII substitutes read as punctuation.
local ARROW = '\129\168';

-- A function, not a shared table: the settings library merges by reference and one
-- character's readings would leak into the next.
local function fresh_defaults()
    return T{ learned_by_char = T{}, floors_by_char = T{}, paid_by_char = T{} };
end

local settings = T{};
local learned = T{};
local floors = T{};
local seen_questlog = false;
-- Each packet carries one area's whole list, so a slot is replaced wholesale.
local point_paid = {};
-- Reseeds on import, which stops a reload re-announcing what it already knew.
local shown_lvl = T{};
local seed_shown = nil;
local imported_for = nil;
-- The packet lands before the words. Without this the text handler overwrites
-- exact points with a coarser level.
local wire_at = T{};

-- A stored 0 is corruption. nan needs its own test; no range check catches it.
-- The ceiling is per region: Abyssea stops at 6, a nation runs to 9.
local function clamp(v, region)
    local l = tonumber(v);
    if not l then return nil; end
    if (l ~= l) then return nil; end
    l = math.floor(l);
    if (l < 1) or (l > max_level(region)) then return nil; end
    return l;
end

local MONTHS = T{ 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec' };

local function today_stamp()
    return tonumber(os.date('%Y%m%d'));
end

--[[ YYYYMMDD integers compare as numbers and survive the settings round trip. ]]
local function date_text(stamp)
    local s = tonumber(stamp);
    if not s then return nil; end
    local y = math.floor(s / 10000);
    local m = math.floor(s / 100) % 100;
    local d = s % 100;
    if (m < 1) or (m > 12) or (d < 1) or (d > 31) then return nil; end
    return ('%s %d, %d'):format(MONTHS[m], d, y);
end

local function char_key()
    local ok, name = pcall(function ()
        return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0);
    end);
    return ((ok and name and #name > 0) and name or 'unknown'):lower();
end

local function current_zone()
    local ok, z = pcall(function ()
        return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0);
    end);
    return ok and z or nil;
end

-- Keyed by character name, unreadable until login, so this re-runs on key change.
local function ensure_import()
    local k = char_key();
    if (k == 'unknown') or (imported_for == k) then return; end
    imported_for = k;
    learned = T{};
    floors = T{};
    wire_at = T{};
    point_paid = {};
    shown_lvl = T{};
    seen_questlog = false;
    for area, rows in pairs((settings.paid_by_char or {})[k] or {}) do
        if (type(rows) == 'table') then
            local clean = {};
            for region, v in pairs(rows) do
                local n = tonumber(v);
                if n and (n == n) and (n >= 0) and (n <= MAX_POINTS) then
                    clean[region] = n;
                end
            end
            point_paid[area] = clean;
        end
    end
    for r, v in pairs((settings.floors_by_char or {})[k] or {}) do
        local l = clamp(v, r);
        if l then floors[r] = l; end
    end
    for r, v in pairs((settings.learned_by_char or {})[k] or {}) do
        local dated = (type(v) == 'table');
        local l = clamp(dated and v.lvl or v, r);
        if l then
            local pts = dated and tonumber(v.pts) or nil;
            if pts and ((pts ~= pts) or (pts < 0) or (pts > MAX_TOTAL_POINTS)) then
                pts = nil;
            end
            learned[r] = { lvl = l, pts = pts, at = dated and tonumber(v.at) or nil };
        end
    end
    seed_shown();
end

-- Floors and payouts rebuild only from the quest log packet.
local function save_state()
    local k = char_key();
    if (k == 'unknown') then return; end
    settings.learned_by_char = settings.learned_by_char or T{};
    settings.learned_by_char[k] = learned;
    settings.floors_by_char = settings.floors_by_char or T{};
    settings.floors_by_char[k] = floors;
    settings.paid_by_char = settings.paid_by_char or T{};
    settings.paid_by_char[k] = point_paid;
    pcall(cfglib.save);
end

-- Evidence for Kazham is evidence for Windurst.
local function set_floor(region, level)
    region = MIRRORS[region] or region;
    local l = clamp(level, region);
    if not l then return; end
    if (not floors[region]) or (floors[region] < l) then floors[region] = l; end
end

-- Measured formulas, not the wiki's: set the nations, read the result back.
local DERIVED = T{
    jeuno = {
        from = { 'sandoria', 'bastok', 'windurst' },
        apply = function (total) return math.floor(total / 2); end,
    },
    rabao_selbina = {
        from = { 'sandoria', 'bastok' },
        apply = function (total) return math.floor(total * 2 / 3); end,
    },
};

local function min_points(region)
    local rec = learned[region];
    if rec and rec.pts then return rec.pts; end
    local best = nil;
    if rec and rec.lvl then best = rec.lvl; end
    local f = floors[region];
    if f and ((not best) or (f > best)) then best = f; end
    if not best then return nil; end
    return ladder(region)[best];
end

local function derived_floor(region)
    local spec = DERIVED[region];
    if not spec then return nil; end
    local total = 0;
    for _, nation in ipairs(spec.from) do
        local p = min_points(nation);
        if not p then return nil; end
        total = total + p;
    end
    return level_for_points(math.min(spec.apply(total), MAX_TOTAL_POINTS));
end

-- Payouts come from a different server, so a total is refused once it beats a real
-- reading. The veto holds only while that reading is the best known.
local function points_floor(region)
    local pts = nil;
    for _, rows in pairs(point_paid) do
        if rows[region] then pts = (pts or 0) + rows[region]; end
    end
    if not pts then return nil; end
    local lvl = level_for_points(pts, region);
    local rec = learned[region];
    if rec and rec.lvl and (lvl > rec.lvl) then
        local f = floors[region];
        if (not f) or (f <= rec.lvl) then return nil; end
    end
    return lvl, pts;
end

-- 2 x Jeuno minus San d'Oria leaves Bastok plus Windurst, exact to the point
-- integer halving costs. Breaks silently where fame is capped.
local function combined_nations()
    local sd, jn = learned['sandoria'], learned['jeuno'];
    if not (sd and sd.pts and jn and jn.pts) then return nil; end
    local total = (2 * jn.pts) - sd.pts;
    if (total <= 0) or (total > MAX_TOTAL_POINTS) then return nil; end
    local least = (min_points('bastok') or 0) + (min_points('windurst') or 0);
    if (total < least) then return nil; end
    return total;
end

local function get_fame(region)
    local probe = MIRRORS[region] or region;
    local mirrored = MIRRORS[region] ~= nil;
    local rec = learned[probe];
    local exact = rec and rec.lvl or nil;
    local at = rec and rec.at or nil;
    local pts = rec and rec.pts or nil;
    local floor_ = floors[probe];

    -- A derived value competes as a floor, never as exact: its inputs were exact
    -- only when taken.
    local derived = derived_floor(probe);
    local src_floor = 'floor';
    if derived and ((not floor_) or (derived > floor_)) then
        floor_, src_floor = derived, 'derived';
    end

    local paid = points_floor(probe);
    if paid and ((not floor_) or (paid > floor_)) then
        floor_, src_floor = paid, 'floor';
    end

    if exact and ((not floor_) or (exact >= floor_)) then
        return exact, 'exact', mirrored, at, pts;
    end
    if floor_ then
        return floor_, src_floor, mirrored, at, pts;
    end
    if exact then
        return exact, 'exact', mirrored, at, pts;
    end
    return nil, nil, mirrored, at, pts;
end

-- Everything from disk counts as known, or the first zone after a reload announces
-- old levels.
seed_shown = function ()
    for _, r in ipairs(REGIONS) do
        local lvl = get_fame(r.key);
        if lvl then shown_lvl[r.key] = lvl; end
    end
end

local PROMPT_CHARS = string.char(0x7F, 0x31);

local function clean_text(s)
    if (type(s) ~= 'string') then return nil, nil; end
    s = s:gsub('\30.', ''):gsub('\31.', '');
    s = s:gsub(PROMPT_CHARS, '');
    s = s:gsub('[%z\1-\8\11\12\14-\31\127]', ' ');
    s = s:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '');
    if (s == '') then return nil, nil; end
    local npc, line = s:match('^(.-) : (.*)$');
    if npc and (#npc < 32) then
        return npc, line;
    end
    return nil, s;
end

-- Anchors use typographic apostrophes, the client emits ASCII. Fold both.
local function fold_text(s)
    s = s:lower();
    s = s:gsub('\226\128\153', "'");
    s = s:gsub('\226\128\152', "'");
    s = s:gsub('\146', "'");
    s = s:gsub('`', "'");
    s = s:gsub('is not', "isn't");
    s = s:gsub('does not', "doesn't");
    s = s:gsub('are not', "aren't");
    s = s:gsub('%s+', ' ');
    return s;
end

local function classify(npc, line, zone)
    if (not npc) or (not line) then return nil; end
    local lnpc, lline = npc:lower(), fold_text(line);
    -- Four checkers share a name with an Abyssea counterpart, so a name match in the
    -- wrong zone is the wrong entry. Stopping at the first drops one of the pair.
    for region, cfg in pairs(DIALOGUE) do
        if (cfg.npc:lower() == lnpc)
            and not (cfg.zone and zone and (cfg.zone ~= zone)) then
            local best_lvl, best_len = nil, -1;
            for lvl, anchors in pairs(cfg.levels) do
                for _, a in ipairs(anchors) do
                    local fa = fold_text(a);
                    if (#fa > best_len) and lline:find(fa, 1, true) then
                        best_lvl, best_len = lvl, #fa;
                    end
                end
            end
            -- Kazham reads Windurst's fame; the wire path redirects too.
            if best_lvl then return (MIRRORS[region] or region), best_lvl; end
        end
    end
    return nil;
end

-- Classifies without storing: writing here would beat the wire's exact points.
local function observe(text, zone)
    local npc, line = clean_text(text);
    if not npc then return nil; end
    local region, lvl = classify(npc, line, zone);
    if region and lvl then
        return region, lvl, (learned[region] and learned[region].lvl or nil);
    end
    return nil;
end

local function u16_at(d, off)
    local a, b = d:byte(off + 1), d:byte(off + 2);
    if (not a) or (not b) then return nil; end
    return a + b * 256;
end

local function u32_at(d, off)
    local a, b, c, e = d:byte(off + 1), d:byte(off + 2), d:byte(off + 3), d:byte(off + 4);
    if (not a) or (not b) or (not c) or (not e) then return nil; end
    return a + b * 256 + c * 65536 + e * 16777216;
end

-- Offsets differ per packet; see LEVEL_EVENTS above.
local function read_event(id, d)
    if (id == 0x032) then
        return u16_at(d, 0x0A), u16_at(d, 0x0C), nil, nil;
    end
    return u16_at(d, 0x2A), u16_at(d, 0x2C), u32_at(d, 0x08), d;
end

local function classify_event(zone, event, param, raw)
    local lp = LEVEL_PARAM_EVENTS[zone];
    if lp and (event == lp.event) and raw then
        local lvl = clamp(u32_at(raw, lp.offset), lp.region);
        if not lvl then return nil; end
        return lp.region, lvl, nil;
    end

    local pe = POINT_EVENTS[zone];
    if pe and (event == pe.event) then
        if (type(param) ~= 'number') or (param ~= param)
            or (param < 0) or (param > MAX_TOTAL_POINTS) then
            return nil;
        end
        return pe.region, level_for_points(param, pe.region), param;
    end

    local le = LEVEL_EVENTS[zone];
    if not le then return nil; end
    if le.nine and (event == le.nine) then
        return le.region, 9, nil;
    end
    if (event > le.base) and (event <= le.base + max_level(le.region)) then
        return le.region, event - le.base, nil;
    end
    return nil;
end

local function msg(s)
    print(chat.header(addon.name):append(chat.message(s)));
end

local function region_name(region)
    for _, r in ipairs(REGIONS) do
        if (r.key == region) then return r.short or r.name; end
    end
    return region;
end

local function region_color(region)
    for _, r in ipairs(REGIONS) do
        if (r.key == region) then return r.color; end
    end
    return GREY;
end

-- 0x056: sub-type u16 at 0x24, flag blob at 0x04. Bit N set means quest id N is in
-- that list, low bit first within each byte.
local function handle_questlog(d)
    if (type(d) ~= 'string') or (#d < 0x26) then return; end
    local t = d:byte(0x25) + d:byte(0x26) * 256;
    local sub = SUBTYPES[t];
    if not sub then return; end
    local gates = GATES[sub.area];
    seen_questlog = true;
    if not gates then return; end
    local len = sub.len or 32;
    if (#d < 4 + len) then return; end
    local blob = d:sub(5, 4 + len);
    for id, gate in pairs(gates) do
        local byte = blob:byte(math.floor(id / 8) + 1);
        if byte and (bit.band(byte, bit.lshift(1, id % 8)) ~= 0) then
            set_floor(REGION_KEYS[gate[1]], gate[2]);
        end
    end

        -- Rebuilt per area, never accumulated: a replayed packet would double it.
    local paid = REWARDS[sub.area];
    if sub.done and paid then
        local totals = {};
        for id, row in pairs(paid) do
            local byte = blob:byte(math.floor(id / 8) + 1);
            if byte and (bit.band(byte, bit.lshift(1, id % 8)) ~= 0) then
                local region = REGION_KEYS[row[1]];
                region = MIRRORS[region] or region;
                totals[region] = (totals[region] or 0) + row[2];
            end
        end
        point_paid[sub.area] = totals;
    end

        -- A rise over a known level speaks; the first population is estimates arriving.
    for _, r in ipairs(REGIONS) do
        local lvl, src = get_fame(r.key);
        if lvl and shown_lvl[r.key] and (lvl > shown_lvl[r.key]) and (src ~= 'exact') then
            print(chat.header(addon.name):append(chat.color1(GREY,
                ('\30%c%s\30%c fame: \31%c%d\30%c %s \31%c%d\30%c (Minimum)')
                :format(r.color, region_name(r.key), GREY, HINT, shown_lvl[r.key],
                        GREY, ARROW, HINT, lvl, GREY))));
        end
        if lvl then shown_lvl[r.key] = math.max(shown_lvl[r.key] or 0, lvl); end
    end
    -- Once per packet: 297 gates would rewrite the settings file 297 times a zone.
    save_state();
end


local function report_reading(region, lvl, pts, prev)
    local col = region_color(region);
    local text = ('\30%c%s\30%c fame: '):format(col, region_name(region), GREY);
    if prev and (lvl > prev) then
        text = text .. ('\31%c%d\30%c %s \31%c%d\30%c')
            :format(HINT, prev, GREY, ARROW, HINT, lvl, GREY);
    else
        text = text .. ('\31%c%d\30%c'):format(HINT, lvl, GREY);
    end
    if pts then
        text = text .. (' (%d Points)'):format(pts);
    end
    print(chat.header(addon.name):append(chat.color1(GREY, text)));
    save_state();
end

local function handle_checker(id, d)
    if (type(d) ~= 'string') or (#d < 0x30) then return; end
    local zone, event, param, raw = read_event(id, d);
    if (not zone) or (not event) then return; end
    local region, lvl, pts = classify_event(zone, event, param, raw);
    if not region then return; end

    local prev = shown_lvl[region];
    learned[region] = { lvl = lvl, pts = pts, at = today_stamp() };
    wire_at[region] = os.time();
    shown_lvl[region] = math.max(prev or 0, lvl);
    report_reading(region, lvl, pts, prev);
end

-- Never answered, or the quest log has since outproven the old answer.
local function worth_a_visit(src)
    return src ~= 'exact';
end

-- Checking one Abyssea zone reveals the other eight.
local function families_seen()
    local seen = T{};
    for _, r in ipairs(REGIONS) do
        if r.family and get_fame(r.key) then seen[r.family] = true; end
    end
    return seen;
end

local function shows(r, seen)
    if r.family then return seen[r.family] == true; end
    if r.optional then return get_fame(r.key) ~= nil; end
    return true;
end

-- The + marks a floor, which can rise. At the ceiling it cannot, so it goes.
local function level_text(lvl, src, region)
    if not lvl then return '?'; end
    if (src ~= 'floor') and (src ~= 'derived') then return tostring(lvl); end
    if (lvl >= max_level(region)) then return tostring(lvl); end
    return lvl .. '+';
end

-- Only the two city point events, the pair recovered from them, and the Abyssea
-- events that pass points give a raw score. Elsewhere a number is unobtainable.
local POINTS_POSSIBLE = T{};
for _, pe in pairs(POINT_EVENTS) do POINTS_POSSIBLE[pe.region] = true; end
for k in pairs(PARTNER) do POINTS_POSSIBLE[k] = true; end

-- The viewmodel. The suite reads this same table.
local function build_view()
    ensure_import();

    local seen = families_seen();
    local pair = combined_nations();
    local view = { rows = T{}, any = false, famous = true };

    for _, r in ipairs(REGIONS) do
        if shows(r, seen) then
            local lvl, src, _, _, pts = get_fame(r.key);
            local probe = MIRRORS[r.key] or r.key;
            local c = CHECKERS[probe];
            local rec = learned[probe];
            local max = max_level(r.key);
            local row = {
                key = r.key, name = r.name, tails = r.tail,
                abyssea = (r.family == 'abyssea'),
                lvl = lvl, src = src, max = max,
                at_max = (lvl ~= nil) and (lvl >= max),
                level_text = level_text(lvl, src, r.key),
                pts = pts,
                pts_possible = POINTS_POSSIBLE[r.key] == true,
                npc = c.npc, zone = c.zone, pos = c.pos, also = c.also,
                checked = (rec and rec.at) and date_text(rec.at) or nil,
                visit = (not lvl) or worth_a_visit(src),
            };
            -- Pair figure only where no exact score answers.
            if (not pts) and pair and PARTNER[r.key] then
                row.pair = pair;
                row.partner = PARTNER[r.key];
            end
            view.rows[#view.rows + 1] = row;
            if lvl then view.any = true; end
            if (not lvl) or (lvl < max) then view.famous = false; end
        end
    end

    -- Hint precedence, highest first.
    if view.famous then
        view.hint = nil;
    elseif next(floors) == nil then
        if view.any and seen_questlog then
            view.hint = nil;
        else
            view.hint = seen_questlog and 'nothing_known' or 'zone_first';
        end
    elseif not seen_questlog then
        view.hint = 'zone_refresh';
    end

    return view;
end

ashita.events.register('load', 'load_cb', function ()
    settings = cfglib.load(fresh_defaults());
    ensure_import();
end);

ashita.events.register('unload', 'unload_cb', function ()
    pcall(cfglib.save);
end);

-- Fires on every zone, not only a character switch: the library saves and re-reads
-- around each zone line.
cfglib.register('settings', 'settings_update', function (s)
    if (s ~= nil) then
        settings = s;
        ensure_import();
    end
end);

ashita.events.register('packet_in', 'packet_in_cb', function (e)
    if (e.id == 0x056) then
        -- Before the gates: this packet is the only thing that fills floors.
        ensure_import();
        pcall(handle_questlog, e.data);
    elseif (e.id == 0x032) or (e.id == 0x034) then
        ensure_import();
        pcall(handle_checker, e.id, e.data);
    end
end);

ashita.events.register('text_in', 'text_in_cb', function (e)
    if (bit.band(e.mode, 0xFF) ~= 150) then return; end
    ensure_import();
    local ok, region, lvl = pcall(observe, e.message, current_zone());
    if not (ok and region) then return; end

        -- The words are a fallback and must not undo the wire, which lands first.
    local recent = wire_at[region];
    if recent and (os.time() - recent <= 10) then return; end

    local prev = shown_lvl[region];
    learned[region] = { lvl = lvl, at = today_stamp() };
    shown_lvl[region] = math.max(prev or 0, lvl);
    report_reading(region, lvl, nil, prev);
end);

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    local cmd = (#args > 0) and string.lower(args[1]) or '';
    if (cmd ~= '/fame') and (cmd ~= '/paparazzi') then
        return;
    end
    -- Trailing words ignored: /fame npc lands on the window.
    e.blocked = true;
    ensure_import();
    ui.Toggle();
end);

-- Render flags catch cutscene and zoning: 0x200 visible, 0x4000 hidden.
-- Signature is atom0s's, same helper musictoggle uses.
local pInterfaceHidden = ashita.memory.find('FFXiMain.dll', 0, '8B4424046A016A0050B9????????E8????????F6D81BC040C3', 0, 0);

local function interface_hidden()
    if (pInterfaceHidden ~= 0) then
        local ptr = ashita.memory.read_uint32(pInterfaceHidden + 10);
        if (ptr ~= 0) and (ashita.memory.read_uint8(ptr + 0xB4) == 1) then
            return true;
        end
    end

    local index = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
    if (index == 0) then return true; end

    local flags = AshitaCore:GetMemoryManager():GetEntity():GetRenderFlags0(index);
    return (bit.band(flags, 0x200) ~= 0x200) or (bit.band(flags, 0x4000) ~= 0);
end

ashita.events.register('d3d_present', 'present_cb', function ()
    if (not ui.IsOpen()) then return; end
    if (AshitaCore:GetFontManager():GetVisible() == false)
        or (AshitaCore:GetGuiManager():GetVisible() == false)
        or (AshitaCore:GetPrimitiveManager():GetVisible() == false) then
        return;
    end
    if interface_hidden() then return; end
    ui.Draw(build_view());
end);
