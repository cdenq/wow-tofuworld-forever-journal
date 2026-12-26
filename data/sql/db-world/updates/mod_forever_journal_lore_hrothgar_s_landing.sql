-- mod-forever-journal: lore of Hrothgar's Landing (zone 4742).
-- Generated from data/lore/*.json by tools/build_lore_sql.py; edit the JSON, not this file.

DELETE FROM `mod_forever_journal_lore_trigger` WHERE `Entry` BETWEEN 4742000 AND 4742999;
DELETE FROM `mod_forever_journal_lore` WHERE `ID` BETWEEN 4742000 AND 4742999;

INSERT INTO `mod_forever_journal_lore` (`ID`, `Zone`, `Kind`, `SortOrder`, `Faction`, `Races`, `Classes`, `Era`, `Title`, `Body`, `Sources`) VALUES
(4742000, 4742, 0, 1, 0, 0, 0, 0, 'Hrothgar''s Landing', 'Hrothgar''s Landing is a small island in the North Sea, off the northern coast of Icecrown and across the strait from the Argent Tournament Grounds. Mist shrouds it. Tuskarr lived here until the kvaldir, fearsome vrykul of the sea, put the village to the sword and gave the island their leader''s name.\n\nNow their longships ride in its harbor and krakens answer their call in the waters around it. From here they fall upon supply ships bound for the Argent Crusade, the Silver Covenant, and the Sunreavers. Tuskarr statues still stand in a circle on the island, and the dead of the village have found no rest. Few land here by choice.', 'quests 14074, 14077, 14080, 14101, 14108 texts; warcraft.wiki.gg: Hrothgar''s Landing'),
(4742300, 4742, 2, 1, 0, 0, 0, 0, 'Drottinn Hrothgar', 'A veteran raider who leads the kvaldir of the island and styles himself king of the seas. He means to control these waters, which would leave the crusaders stranded at the Lich King''s mercy.\n\nA captured war horn, blown among the tuskarr statues in the northeast, calls him out. His defeat sets his followers quarreling among themselves.', 'quest 14101 text and turn-in; creature 34980 speech'),
(4742301, 4742, 2, 2, 0, 0, 0, 0, 'Mistcaller Yngvar', 'A kvaldir who works from a cave on the western side of the island. He shapes the mists that hide the raiders and the sea beasts at their command.\n\nA charm can reveal him where he hides. Orders captured from his people say that their great attacks are to wait until he has consulted an omen called the Heart of the Mists.', 'quests 14102, 24442 texts'),
(4742302, 4742, 2, 3, 0, 0, 0, 0, 'Ornolf the Scarred', 'A raider famous among the kvaldir for taking ships. He commands Bor''s Fury, which lies at anchor on the east side of the harbor, and he and his crew were among those who murdered the tuskarr villagers.\n\nRaising a captured banner on his own deck is the surest way to draw him into a fight.', 'quest 14104 text'),
(4742303, 4742, 2, 4, 0, 0, 0, 0, 'Justicar Mariel Trueheart', 'Seneschal of the Argent Tournament, who waits at the tournament grounds south of the strait. She receives the attack plans and the seeing crystal taken from Yngvar''s cave.\n\nShe understands that the theft will not hold the kvaldir for long, but the delay gives word a chance to reach the Alliance and the Horde.', 'quest 24442 text and turn-in; creature 33817 subname'),
(4742400, 4742, 3, 1, 0, 0, 0, 0, 'The Fall of the Tuskarr Village', 'A tuskarr settlement once stood on the island. The kvaldir came out of the sea, killed the villagers, and took the place for their own, giving it the name of their lord. Ornolf the Scarred and his crew had a share in the killing.\n\nThe mists that cover the island hold the spirits of the slain. Crusaders moved by the preaching of Confessor Paletress go ashore to read the rites for the dead over their bodies, so that they may escape the fog and find peace.', 'quests 14077, 14104, 14140 texts'),
(4742401, 4742, 3, 2, 0, 0, 0, 0, 'The Fight for the Strait', 'Once the tournament grounds rose on the coast of Icecrown, the kvaldir became a threat to every ship that supplied them. One vessel full of food was taken to the island with its crew slain.\n\nThe Sunreavers and the Silver Covenant sent ships north against the raiders, only to be caught by boarding parties and by a kraken called up from the deep. Champions flown out to their aid drive off the beast, break the summoning, and help the crews hold their decks.', 'quests 14074, 14108, 14136, 14152 texts'),
(4742402, 4742, 3, 3, 0, 0, 0, 0, 'The Planned Invasion', 'The kvaldir have more in mind than the strait. Among their captured orders is a chart of Kalimdor and the old eastern continent, its chief towns picked out, and the captains have drawn up plans for a string of devastating raids against them.\n\nTaking the Heart of the Mists from the Mistcaller''s cave delays the attacks. It is only a delay, and both the Horde and the Alliance need the warning.', 'quest 24442 text and turn-in');

INSERT INTO `mod_forever_journal_lore_trigger` (`Entry`, `Type`, `Value`, `Area`) VALUES
(4742000, 1, 4742, ''),
(4742300, 3, 34980, ''),
(4742300, 4, 14101, ''),
(4742300, 5, 14101, ''),
(4742301, 3, 34965, ''),
(4742301, 4, 14102, ''),
(4742301, 5, 14102, ''),
(4742302, 3, 35012, ''),
(4742302, 4, 14104, ''),
(4742302, 5, 14104, ''),
(4742303, 2, 33817, ''),
(4742303, 5, 24442, ''),
(4742400, 4, 14077, ''),
(4742400, 5, 14077, ''),
(4742400, 4, 14080, ''),
(4742401, 4, 14108, ''),
(4742401, 4, 14136, ''),
(4742401, 4, 14152, ''),
(4742401, 4, 14074, ''),
(4742402, 4, 24442, ''),
(4742402, 5, 24442, '');
