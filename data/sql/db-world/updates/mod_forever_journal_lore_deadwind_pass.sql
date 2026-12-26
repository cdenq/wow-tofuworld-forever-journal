-- mod-forever-journal: lore of Deadwind Pass (zone 41).
-- Generated from data/lore/*.json by tools/build_lore_sql.py; edit the JSON, not this file.

DELETE FROM `mod_forever_journal_lore_trigger` WHERE `Entry` BETWEEN 41000 AND 41999;
DELETE FROM `mod_forever_journal_lore` WHERE `ID` BETWEEN 41000 AND 41999;

INSERT INTO `mod_forever_journal_lore` (`ID`, `Zone`, `Kind`, `SortOrder`, `Faction`, `Races`, `Classes`, `Era`, `Title`, `Body`, `Sources`) VALUES
(41000, 41, 0, 1, 0, 0, 0, 0, 'Deadwind Pass', 'A grey, barren cleft in the mountains between Duskwood and the Swamp of Sorrows, where almost nothing green survives and the wind seems to carry no life with it. Ogres squat in the ravines, sky shadows wheel above, and the dead are restless.\n\nAt its heart rises Karazhan, the tower of Medivh, last Guardian of Tirisfal. Many ley lines of the world meet beneath it. Since the Guardian''s death the tower and the land about it have been darkened, and the mages of the Violet Eye now keep watch at its door.\n\nRiders out of this pass have brought terror as far as the farms of Duskwood.', 'creature 17613 and 18253 gossip; quest 95 description; warcraft.wiki.gg: Deadwind Pass'),
(41001, 41, 1, 1, 0, 0, 0, 0, 'Karazhan', 'The pale tower of Medivh, built where the ley lines of Azeroth converge. Ghosts crowd its grounds: restless shades, damned souls, wailing spectres, and caretakers who still will not leave their posts.\n\nArchmages of the Violet Eye have set up outside. Agents they send in have a way of not coming back, and the energies that ought to pour from such a place have gone strangely silent, save for a faint demonic echo.', 'quests 9630, 9824, 9825 texts; creature 17613 gossip; creatures 12377 to 12379, 7370'),
(41002, 41, 1, 2, 0, 0, 0, 0, 'Deadwind Ravine', 'The long, bare ravine that carries the road through the pass, between walls of dead grey stone. Sky shadows circle overhead and ley sprites flicker here and there, drawn by the currents of power that run toward the tower.\n\nTravellers between Duskwood and the eastern swamp have little choice but to come this way, and few choose to stop.', 'creatures 7376, 12381; creature 17613 gossip (ley lines)'),
(41003, 41, 1, 3, 0, 0, 0, 0, 'The Vice', 'A narrow, crooked stretch of the pass where the Deadwind ogres have dug in with their camps and mounds. Brutes, maulers, warlocks, and ogre magi hold it, and they fall on anyone who tries the road to Karazhan.\n\nThe living are not the only inhabitants. Damned souls, spectres, and unliving caretakers drift among the rocks.', 'creatures 7369, 7371, 7372, 7379, 12377 to 12379; warcraft.wiki.gg: Deadwind Pass'),
(41004, 41, 1, 4, 0, 0, 0, 0, 'Morgan''s Plot', 'A graveyard near the tower. A small human village with its church once grew up in the shadow of Karazhan, and both were long ago abandoned.\n\nRestless shades and wailing spectres linger among what is left. A spirit healer also keeps vigil here, offering the only welcome that the place has to give.', 'creatures 6491, 7370, 12377; warcraft.wiki.gg: Deadwind Pass (Morgan''s Plot)'),
(41005, 41, 1, 5, 0, 0, 0, 0, 'Deadman''s Crossing', 'A crossing place in the pass, well named. No one makes a home here and no sentry keeps it. It is a meeting of bare tracks in a land of grey rock, where the wind does most of the talking.\n\nThose bound for Duskwood, the swamp, or the tower do best to take their bearings quickly and move on.', 'zone place list; warcraft.wiki.gg: Deadwind Pass (subzone on the map)'),
(41006, 41, 1, 6, 0, 0, 0, 0, 'Sleeping Gorge', 'A still gorge tucked among the mountains of Deadwind. It holds no camp, no road of any consequence, and no one to trade with.\n\nOnly the sky shadows seem to find it worth their while, gliding silently above the rocks. The quiet is complete, and not the comforting sort.', 'creature 7376 found in the area; warcraft.wiki.gg: Deadwind Pass (subzone on the map)'),
(41300, 41, 2, 1, 0, 0, 0, 0, 'Archmage Alturus', 'The mage of the Violet Eye who directs its work from the foot of Karazhan. Alturus is curious about everything and admits that unknowns bother him.\n\nHe collects ghostly essences, takes scryings from the water beneath the tower, and hunts for Medivh''s own journal. Past his prime for climbing, he sends bolder folk inside, and it is to him that they report what they find.', 'quests 9630, 9824, 9825, 9844 texts'),
(41301, 41, 2, 2, 0, 0, 0, 0, 'Archmage Leryda', 'Another of the Violet Eye''s mages at Karazhan. Leryda bestows the order''s signet on those it has come to trust, and warns that the path one chooses with it should not be taken lightly.\n\nLeryda is careful about what is known of the Guardian: the tower darkened when Medivh died, or at least when he was believed to have died.', 'creature 18253 gossip; quest 10729 text'),
(41302, 41, 2, 3, 0, 0, 0, 0, 'Medivh', 'The last Guardian of Tirisfal and master of Karazhan, son of Aegwynn. From before his birth he carried the spirit of Sargeras within him, and it drove him to open the Dark Portal and bring the orcs to Azeroth.\n\nHis friends had to bring him down at the close of that struggle. His tower remains, and with it a journal whose pages hold his memories in a way no ordinary book could.', 'book pages 1936 to 1941; quests 9630, 9645 texts; warcraft.wiki.gg: Deadwind Pass'),
(41303, 41, 2, 4, 0, 0, 0, 0, 'Khadgar', 'Once Medivh''s apprentice, and later a leader of the Alliance expedition into the orc homeworld, Khadgar helped to slay his own master when the Guardian was lost to Sargeras.\n\nHis concern for Karazhan has not ended. He sends trusted agents to the Violet Eye when signs of danger gather at the tower, with a word of caution: the order does vital work, but one should not let it make a tool of anyone.', 'book page 289; quest 9838 description; warcraft.wiki.gg: Deadwind Pass'),
(41400, 41, 3, 1, 0, 0, 0, 0, 'The Fall of the Guardian', 'Karazhan stands where the ley lines meet, and Medivh, son of the Guardian Aegwynn, made it his home. Unknown to all, the dark titan Sargeras had hidden within him since before he was born. Through Medivh the way between worlds was opened, and war came to the kingdoms.\n\nAnduin Lothar and Khadgar slew the Guardian in his tower. His death let loose foul energies that blighted the country around, turning Deadwind to a waste and casting gloom over the woods to the west. The tower has been a place of shadows since.', 'warcraft.wiki.gg: Deadwind Pass; book pages 1936 to 1941; creature 18253 gossip'),
(41401, 41, 3, 2, 0, 0, 0, 0, 'Arcanagos and Nightbane', 'Medivh once fought a blue dragon named Arcanagos and destroyed it. The Violet Eye suspects that the Guardian bound a little of himself into the spells that did it. The charred remains still lie in Deadwind, and fragments of bone in the mountains south of the tower hum with power.\n\nA blackened urn on the Master''s Terrace can call the dead dragon back as the terror named Nightbane. The Violet Eye risks exactly that, in the hope of recovering a trace of the Guardian''s essence and learning what he truly was.', 'quests 9644, 9680 texts'),
(41402, 41, 3, 3, 0, 0, 0, 0, 'The Watch of the Violet Eye', 'The Violet Eye, an order bound to Dalaran, has long kept its eye on Medivh''s tower. When Karazhan was shut, its agent Keanna had already died inside, leaving a coded log behind.\n\nHer last entries told of an emissary of the Burning Legion at the top of the tower. Because Karazhan is a door into the nether and a beacon to other worlds, the mages will not let such a creature hold it, and they have sent champions in to drive it out.', 'quests 9838, 9840, 9844 texts');

INSERT INTO `mod_forever_journal_lore_trigger` (`Entry`, `Type`, `Value`, `Area`) VALUES
(41000, 1, 41, ''),
(41001, 1, 0, 'Karazhan'),
(41001, 2, 17613, ''),
(41001, 4, 9824, ''),
(41002, 1, 0, 'Deadwind Ravine'),
(41002, 3, 7376, ''),
(41003, 1, 0, 'The Vice'),
(41003, 3, 7371, ''),
(41003, 3, 7379, ''),
(41004, 1, 0, 'Morgan''s Plot'),
(41005, 1, 0, 'Deadman''s Crossing'),
(41006, 1, 0, 'Sleeping Gorge'),
(41006, 3, 7376, ''),
(41300, 2, 17613, ''),
(41300, 4, 9825, ''),
(41300, 5, 9840, ''),
(41301, 2, 18253, ''),
(41301, 4, 10729, ''),
(41302, 4, 9630, ''),
(41302, 4, 9645, ''),
(41303, 4, 9838, ''),
(41400, 1, 41, ''),
(41400, 4, 9645, ''),
(41401, 4, 9680, ''),
(41401, 4, 9644, ''),
(41402, 4, 9838, ''),
(41402, 4, 9844, '');
