-- mod-forever-journal: lore of Moonglade (zone 493).
-- Generated from data/lore/*.json by tools/build_lore_sql.py; edit the JSON, not this file.

DELETE FROM `mod_forever_journal_lore_trigger` WHERE `Entry` BETWEEN 493000 AND 493999;
DELETE FROM `mod_forever_journal_lore` WHERE `ID` BETWEEN 493000 AND 493999;

INSERT INTO `mod_forever_journal_lore` (`ID`, `Zone`, `Kind`, `SortOrder`, `Faction`, `Races`, `Classes`, `Era`, `Title`, `Body`, `Sources`) VALUES
(493000, 493, 0, 1, 0, 0, 0, 0, 'Moonglade', 'A sheltered vale high in the mountains of northern Kalimdor, between Felwood and Winterspring, where the grass is green, the water clear, and deer graze without fear. It is sacred ground of the Cenarion Circle, watched over by Keeper Remulos, son of Cenarius.\n\nDruids of the night elves and the tauren both come here, to the village of Nighthaven, the great lake, the shrine, and the barrows where their sleepers walk the Emerald Dream. Disturbances are not welcome, and the wardens stop fighting without asking who started it.\n\nThe peace is real but watchful. A Nightmare troubles the Dream, and what happens to the sleepers there can reach into this quiet place.', 'npcs 11802, 11799, 11832 gossip; quests 8736, 10965 descriptions; pre-Cataclysm lore from memory: Moonglade'),
(493001, 493, 1, 1, 0, 0, 0, 0, 'Nighthaven', 'The village of the Cenarion Circle and the heart of Moonglade, with druids, merchants, and flight keepers for both Thunder Bluff and Darnassus. Night elves and tauren walk its paths side by side.\n\nRabine Saturna directs the Circle''s work from here, Dendrite Starblaze teaches young druids, and Umber minds the archives. Visitors are welcome so long as they respect the balance of nature.', 'npcs 11802, 11939 gossip; quests 6845, 5526 descriptions; reference: Nighthaven'),
(493002, 493, 1, 2, 0, 0, 0, 0, 'Lake Elune''ara', 'The wide, still lake that fills the middle of the glade. Young druids dive into it for a shrine bauble as one of their trials, racing the bauble''s decay to the Shrine of Remulos.\n\nIts waters can dissolve the nightmares that cling to an object. It was above this lake that the Cenarion Circle chose to open a rift and drag the maddened dragon Eranikus out of the Dream.', 'quests 29, 8447 descriptions; npc 11832 lines'),
(493003, 493, 1, 3, 0, 0, 0, 0, 'Shrine of Remulos', 'A shrine in the northwest of Moonglade honoring Keeper Remulos, who guides the Cenarion Circle in preserving nature and balance. The warden Tajarri guards it and warns visitors to behave as befits sacred ground.\n\nThe place lies close to the Emerald Dream. A traveler sent through from here may gather acorns of great restorative power, at the risk of being beset by nightmares.', 'npc 11799 gossip; quests 29, 13074 descriptions'),
(493004, 493, 1, 4, 0, 0, 0, 0, 'Stormrage Barrow Dens', 'Barrows dug into the eastern hills, where druids lie in long sleep while their spirits wander the Emerald Dream. Dreamwardens stand guard over the helpless bodies.\n\nThe sleepers are no longer safe. Phantasmal lashers and living nightmares appear in the dens, and Clintar Dreamwalker, woken with difficulty, speaks of pursuers inside the Dream and an outside force tampering with it.', 'quests 10964, 10965, 10978 texts; reference: Stormrage Barrow Dens'),
(493300, 493, 2, 1, 0, 0, 0, 0, 'Keeper Remulos', 'A keeper of the grove, son of the demigod Cenarius, and the guardian of Moonglade. He worries more each day for the druids who have given up their waking lives to protect the Dream.\n\nBound by duty to Malfurion, Remulos takes on dangerous things. He leads the summoning of Eranikus, and when Tirion Fordring asks for help for a plague-struck crusader, he does not turn the request away.', 'npc 11832 gossip; quests 8735, 8736, 13073 texts'),
(493301, 493, 2, 2, 0, 0, 0, 0, 'Rabine Saturna', 'A leader of the Cenarion Circle in Nighthaven, affectionately called the den mother by at least one archivist, though he is a man of serious concerns. He tells visitors that the answer they seek lies within.\n\nRabine sends agents to Silithus, where an ancient evil stirs, and to the ruins of Dire Maul, where he wants the corrupted Felvine sealed away in a reliquary of purity.', 'npc 11801 gossip and lines; quests 1124, 5526, 5527, 6845 descriptions'),
(493302, 493, 2, 3, 0, 0, 0, 0, 'Dendrite Starblaze', 'A druid of Nighthaven who welcomes all who respect the authority of nature and reminds them that the wardens will end any quarrel without discussion.\n\nYoung druids of both peoples come to Dendrite for their early lessons. He sends them to dive in Lake Elune''ara and to seek the Great Bear Spirit, and he can tell by looking whether they have learned what the spirit teaches.', 'npc 11802 gossip; quests 29, 5929 texts'),
(493303, 493, 2, 4, 0, 0, 0, 0, 'Clintar Dreamwalker', 'A druid sleeping in the southernmost of the Stormrage Barrow Dens, whose spirit is caught in the Emerald Dream. Roused with a ward and a potion, he wakes haunted, looking over his shoulder for things that hunted him.\n\nHe cannot wholly leave the Dream while it remains disturbed. Instead he splits off a fragile fragment of his spirit to recover the relics of Aviana.', 'quests 10964, 10965, 10978 texts'),
(493400, 493, 3, 1, 0, 0, 0, 0, 'A Haven of the Cenarion Circle', 'The demigod Cenarius taught the first druid, Malfurion Stormrage, and after the War of the Ancients the druids of the night elves kept watch over nature while many of them slept in the Dream. Moonglade became their most sacred meeting ground.\n\nIn recent years the tauren have taken up the druid''s path as well, and the Cenarion Circle gathers both. In this glade, at least, members of the Alliance and the Horde share the same village and obey the same peace.', 'page text 642; npcs 11798, 11800 in reference; pre-Cataclysm lore from memory: Moonglade, Cenarion Circle'),
(493401, 493, 3, 2, 0, 0, 0, 0, 'The Redemption of Eranikus', 'Eranikus, a great green dragon, was lost to the Nightmare in the Emerald Dream. With fragments of corruption gathered from the four Dream portals, Remulos drew him into the waking world above Lake Elune''ara, where the dragon sought to destroy the body of Malfurion.\n\nNighthaven had to be defended without slaying him. Tyrande Whisperwind arrived, the madness was driven out, and Eranikus returned to the Dream to set right what he had done.', 'quests 8734, 8735, 8736 texts; npc 11832 lines'),
(493402, 493, 3, 3, 0, 0, 0, 0, 'The Acorn for Bridenbrad', 'During the war in Northrend, the crusader Bridenbrad fell to the Scourge plague. Highlord Tirion Fordring would not abandon so valiant a man and sought the help of beings with power over life, among them Keeper Remulos.\n\nRemulos warned that many had failed to strip away the Scourge''s corruption, yet held that hope remained for one so noble. From his shrine he sent a messenger into the Dream for emerald acorns, and then sent the acorn north.', 'quests 13073, 13074, 13075 texts');

INSERT INTO `mod_forever_journal_lore_trigger` (`Entry`, `Type`, `Value`, `Area`) VALUES
(493000, 1, 493, ''),
(493001, 1, 0, 'Nighthaven'),
(493001, 2, 11801, ''),
(493001, 2, 11802, ''),
(493002, 1, 0, 'Lake Elune''ara'),
(493002, 4, 29, ''),
(493002, 4, 8447, ''),
(493003, 1, 0, 'Shrine of Remulos'),
(493003, 2, 11832, ''),
(493003, 2, 11799, ''),
(493004, 1, 0, 'Stormrage Barrow Dens'),
(493004, 2, 22834, ''),
(493004, 4, 10965, ''),
(493300, 2, 11832, ''),
(493300, 4, 8736, ''),
(493300, 4, 8735, ''),
(493301, 2, 11801, ''),
(493301, 4, 5526, ''),
(493301, 4, 1124, ''),
(493302, 2, 11802, ''),
(493302, 4, 29, ''),
(493302, 4, 5929, ''),
(493303, 2, 22834, ''),
(493303, 4, 10965, ''),
(493303, 3, 22902, ''),
(493400, 1, 0, 'Nighthaven'),
(493400, 2, 11716, ''),
(493400, 2, 11798, ''),
(493401, 1, 0, 'Lake Elune''ara'),
(493401, 5, 8736, ''),
(493401, 4, 8734, ''),
(493402, 1, 0, 'Shrine of Remulos'),
(493402, 4, 13074, ''),
(493402, 5, 13075, '');
