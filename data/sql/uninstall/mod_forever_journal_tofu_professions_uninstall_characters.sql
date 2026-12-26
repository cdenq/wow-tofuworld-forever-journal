-- mod-forever-journal, Tofu Worldview fork: removes the Compendium's slots (acore_characters). Run by hand after taking the module out of the build.
-- Items still in the slots are lost with it: take them out in game first. To see which are left: SELECT account, item, depositor_name FROM mod_forever_journal_tofu_professions_compendium;
DELETE ii FROM `item_instance` ii JOIN `mod_forever_journal_tofu_professions_compendium` t ON t.item_guid = ii.guid WHERE ii.owner_guid = 0;
DROP TABLE IF EXISTS `mod_forever_journal_tofu_professions_compendium`;
