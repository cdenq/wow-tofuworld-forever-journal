-- mod-forever-journal, Tofu Worldview fork: removes the PvP tab's area trigger bindings (Silithyst turn-ins). Run by hand after taking the module out of the build.

DELETE FROM `areatrigger_scripts` WHERE `entry` IN (4162, 4168) AND `ScriptName` = 'journal_tofu_pvp_silithyst';
