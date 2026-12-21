-- mod-forever-journal, Tofu Worldview fork: removes the PvP tab's characters tables. Run by hand after taking the module out of the build, with mod_forever_journal_uninstall_characters.sql.

DROP TABLE IF EXISTS `mod_forever_journal_tofu_pvp_kills`;

DROP TABLE IF EXISTS `mod_forever_journal_tofu_pvp_objectives`;

DROP TABLE IF EXISTS `mod_forever_journal_tofu_pvp_arena_results`;

DROP TABLE IF EXISTS `mod_forever_journal_tofu_pvp_arena_ranks`;
