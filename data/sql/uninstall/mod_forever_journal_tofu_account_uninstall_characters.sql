-- mod-forever-journal, Tofu Worldview fork: removes the shared record table from acore_characters. Run by hand after taking the module out of the build; the records in it are lost.
DROP TABLE IF EXISTS `mod_forever_journal_tofu_account_record`;
