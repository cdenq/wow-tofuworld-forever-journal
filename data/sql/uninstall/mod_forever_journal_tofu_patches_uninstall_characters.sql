-- mod-forever-journal, Tofu Worldview fork: removes the Patch Notes table from acore_characters. Run by hand after taking the module out of the build; every client then sees the newest patch note once more.
DROP TABLE IF EXISTS `mod_forever_journal_tofu_patches_seen`;
