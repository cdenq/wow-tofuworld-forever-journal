-- mod-forever-journal, Tofu Worldview fork: binds the Silithyst turn-in area triggers (4162 Alliance, 4168 Horde; core OutdoorPvPSI.h) to the PvP tab's script, which records the turn-in and returns false, so the core's Silithus world PvP handler still runs (src/JournalTofuPvpProgress.cpp).

DELETE FROM `areatrigger_scripts` WHERE `entry` IN (4162, 4168);
INSERT INTO `areatrigger_scripts` (`entry`, `ScriptName`) VALUES
(4162, 'journal_tofu_pvp_silithyst'),
(4168, 'journal_tofu_pvp_silithyst');
