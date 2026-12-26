-- mod-forever-journal: lore of Crystalsong Forest (zone 2817).
-- Generated from data/lore/*.json by tools/build_lore_sql.py; edit the JSON, not this file.

DELETE FROM `mod_forever_journal_lore_trigger` WHERE `Entry` BETWEEN 2817000 AND 2817999;
DELETE FROM `mod_forever_journal_lore` WHERE `ID` BETWEEN 2817000 AND 2817999;

INSERT INTO `mod_forever_journal_lore` (`ID`, `Zone`, `Kind`, `SortOrder`, `Faction`, `Races`, `Classes`, `Era`, `Title`, `Body`, `Sources`) VALUES
(2817000, 2817, 0, 1, 0, 0, 0, 0, 'Crystalsong Forest', 'Crystalsong Forest is a woodland turned to crystal, lying between Dragonblight and the Storm Peaks with Icecrown to its northwest. Trunks and leaves glitter in pale colors, and strange energy hums through them. Highborne elves lived here in ages past, and their spirits still walk the ruins of Shandaral.\n\nThe floating city of Dalaran now hangs above the trees. Below it the Kirin Tor keep a foothold, high elves and blood elves vie for the old elven ruins, and the blue dragonflight holds its own ground. Creatures gorged on the crystal''s power creep through the eastern thickets. The ground here is quiet, but hardly safe.', 'quests 12791, 13135, 13616 texts; warcraft.wiki.gg: Crystalsong Forest'),
(2817001, 2817, 1, 1, 0, 0, 0, 0, 'The Great Tree', 'An immense tree at the western end of Crystalsong Forest. Young crystal oaks grow around its foot, and their timber is good enough for planks and scaffolding.\n\nThat has not gone unnoticed. Builders with an eye on the cost of shipping lumber from the Grizzly Hills have been known to send a discreet axe this way.', 'quest 13627 text'),
(2817002, 2817, 1, 2, 0, 0, 0, 0, 'The Twilight Rivulet', 'A stretch of the forest around a stream, over which the city of Dalaran floats. Travelers on the ground walk in its shadow.\n\nOverhead live the leaders of the Kirin Tor and the envoys of the peoples who have gathered there, but below there is only the crystal wood and the water.', 'quest 12791 text (Dalaran floats over Crystalsong); creature list at The Twilight Rivulet (Dalaran residents)'),
(2817003, 2817, 1, 3, 0, 0, 0, 0, 'The Decrepit Flow', 'A tired watercourse in Crystalsong Forest, running among trunks and fallen limbs of crystal. No camp stands on its banks and no one makes a home beside it.\n\nIt is a quiet corner of a wood that was once full of elven life, before magic froze everything into glass. Little is told of it.', 'AreaTable name; creature list (nobody spawned); warcraft.wiki.gg: Crystalsong Forest'),
(2817004, 2817, 1, 4, 0, 0, 0, 0, 'Forlorn Woods', 'The central reaches of the crystal forest, stretching beneath Dalaran and past the old night elf ruins. Unbound seers gather near those ruins and carry crystals that can show the truth about how a person died.\n\nTrouble brews here as well. A ledger of dubious dealings names a spot in these woods, northwest of the Mirror of Twilight.', 'quests 13641, 24652 texts'),
(2817005, 2817, 1, 5, 0, 0, 0, 0, 'Ruins of Shandaral', 'The broken remains of the Highborne settlement of Shandaral. The spirits of its druids, hunters, and warriors still walk here with their spirit wolves, among unbound dryads, ents, and tricksters.\n\nIts stonework is prized. Masons of the war effort have come for elven blocks to raise their own walls, and others have found the ruins a handy place for secret meetings.', 'creature list at Ruins of Shandaral; quests 13130, 13654 texts'),
(2817006, 2817, 1, 6, 0, 0, 0, 0, 'The Azure Front', 'A part of Crystalsong held by the blue dragonflight. Crystal wyrms, scalebanes, and shapers of mana keep watch, and surge needles have been raised to draw on the magic of the land.\n\nGrove walkers still wander here too, among trees whose power the dragons mean to use.', 'creature list at The Azure Front; warcraft.wiki.gg: Crystalsong Forest (Azure Front, surge needles)'),
(2817007, 2817, 1, 7, 0, 0, 0, 0, 'Violet Stand', 'The Kirin Tor''s foothold on the ground beneath Dalaran, where a crystal carries travelers between the forest and the city above. Warmages guard it, a librarian and a gatekeeper attend it, and a magical barrier has shielded it from the dangers of the wood.\n\nFor those who live in Dalaran it is the way down to solid ground, and for those on foot in the forest it is the way up.', 'quest 12790 text; creature list at Violet Stand; warcraft.wiki.gg: Violet Stand'),
(2817008, 2817, 1, 8, 0, 0, 0, 0, 'The Unbound Thicket', 'A tangle at the eastern edge of Crystalsong Forest, thick with life that has a hunger for magic. Each creature here holds a store of pure crystal energy, enough to do terrible harm if it ever broke loose.\n\nAncients stand among the trees, and crystalline heartwood lies on the ground for those bold enough to gather it.', 'quests 13130, 13135 texts; creature list at The Unbound Thicket'),
(2817009, 2817, 1, 9, 0, 0, 0, 0, 'Sunreaver''s Command', 'A ruined Highborne tower claimed by the Sunreavers, the blood elves of Dalaran, and used as the Horde''s post in Crystalsong. Scout Captain Elsia commands it.\n\nSunreaver hawkriders patrol from here, and dragonhawks carry riders out across the forest and beyond. It looks out over a wood that elves of another age once ruled.', 'creature list at Sunreaver''s Command; warcraft.wiki.gg: Crystalsong Forest (two ruined Highborne towers)'),
(2817010, 2817, 1, 10, 0, 0, 0, 0, 'Windrunner''s Overlook', 'A ruined Highborne tower held by the Silver Covenant, the high elves of Dalaran, and used as the Alliance''s post in Crystalsong. Scout Captain Daelin commands it.\n\nIts horsemen ride the surrounding wood, and hippogryphs wait for those who need to travel farther. From its height the high elves keep a wary eye on their rivals.', 'creature list at Windrunner''s Overlook; warcraft.wiki.gg: Crystalsong Forest (two ruined Highborne towers)'),
(2817300, 2817, 2, 1, 0, 0, 0, 0, 'Rhonin', 'A human mage who leads the Kirin Tor, the council of wizards that rules Dalaran. It was under him that the city left its old home and came north to float over Crystalsong, within reach of the war against the Lich King and against the blue dragonflight.\n\nHe receives the champions of both Alliance and Horde in a city meant to be open to each.', 'creature 16128 name, subname, gossip and speech; quest 12791 text'),
(2817301, 2817, 2, 2, 0, 0, 0, 0, 'Vereesa Windrunner', 'Ranger-General of the Silver Covenant, the order of high elves that stands for the Alliance in Dalaran. She is the youngest of the Windrunner sisters and the wife of Rhonin.\n\nShe has no love for the Sunreavers or for the Horde they serve, and her rangers watch the elven ruins of Crystalsong from their tower.', 'creature 30115 subname; pre-Cataclysm lore: Vereesa Windrunner, wife of Rhonin, Silver Covenant'),
(2817302, 2817, 2, 3, 0, 0, 0, 0, 'Archmage Aethas Sunreaver', 'A blood elf archmage of the Kirin Tor and founder of the Sunreavers, who speak for the Horde in Dalaran. He won his people a place in the city again despite the old bitterness of the high elves.\n\nHis images reach far afield, directing the study of the blue dragonflight from Horde camps, and his followers hold a tower in this forest.', 'creature 30116 subname; quests 11999, 12005 texts (images at Agmar''s Hammer); pre-Cataclysm lore: the Sunreavers'),
(2817303, 2817, 2, 4, 0, 0, 0, 0, 'Zidormi', 'A keeper of passages who waits in the city of Dalaran, high above Crystalsong Forest. Her art can carry a traveler at once to far Tanaris and the Caverns of Time under its sands, where the bronze dragonflight watches over the course of history. She waits for any who wish to make the journey.', 'creature 31848 gossip'),
(2817400, 2817, 3, 1, 0, 0, 0, 0, 'The Forest Turns to Crystal', 'The Highborne of Shandaral built in stone among living trees. Today the trees are crystal, the halls are broken, and the dead still walk as druids, hunters, and warriors with their spirit wolves beside them. How the change came about is not certain.\n\nThe mark it left is plain enough. Creatures of the eastern thicket hunger for magic and carry pure crystal energy inside them, enough to kill many if it broke loose. Fallen heartwood resists rot and plague, and even the old elven masonry has taken on the same strange virtue.', 'quests 13130, 13135 texts; creature list at Ruins of Shandaral'),
(2817401, 2817, 3, 2, 0, 0, 0, 0, 'Dalaran Comes North', 'The mage city of Dalaran once stood on the shore of Lordamere Lake, shut away beneath a protective dome. With Northrend in turmoil, the Kirin Tor lifted the entire city and moved it across the sea.\n\nIt now floats above Crystalsong Forest, reached by teleporting from the Violet Stand or by a mage''s spell. Within its walls both the Silver Covenant and the Sunreavers have their quarters, and the city that rose over a ruined elven wood has become the meeting place of the northern war.', 'quests 12790, 12791 texts');

INSERT INTO `mod_forever_journal_lore_trigger` (`Entry`, `Type`, `Value`, `Area`) VALUES
(2817000, 1, 2817, ''),
(2817001, 1, 0, 'The Great Tree'),
(2817002, 1, 0, 'The Twilight Rivulet'),
(2817003, 1, 0, 'The Decrepit Flow'),
(2817004, 1, 0, 'Forlorn Woods'),
(2817005, 1, 0, 'Ruins of Shandaral'),
(2817005, 3, 30865, ''),
(2817005, 3, 30863, ''),
(2817006, 1, 0, 'The Azure Front'),
(2817006, 3, 31393, ''),
(2817006, 3, 31402, ''),
(2817007, 1, 0, 'Violet Stand'),
(2817008, 1, 0, 'The Unbound Thicket'),
(2817008, 3, 30861, ''),
(2817009, 1, 0, 'Sunreaver''s Command'),
(2817009, 3, 30259, ''),
(2817010, 1, 0, 'Windrunner''s Overlook'),
(2817010, 3, 30261, ''),
(2817300, 2, 16128, ''),
(2817301, 2, 30115, ''),
(2817302, 2, 30116, ''),
(2817303, 2, 31848, ''),
(2817400, 4, 13135, ''),
(2817400, 1, 0, 'Ruins of Shandaral'),
(2817401, 4, 12791, ''),
(2817401, 4, 12794, ''),
(2817401, 4, 12790, '');
